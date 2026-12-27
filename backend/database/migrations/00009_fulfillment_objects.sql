-- +goose Up
SET LOCAL check_function_bodies = off;
-- +goose StatementBegin
CREATE FUNCTION fulfillment.acknowledge_arrival(subject uuid, target bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; a fulfillment.delivery_arrivals;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 PERFORM 1 FROM commerce.orders WHERE id=target AND customer_person_id=person AND status='ready' FOR UPDATE;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=target AND stage='picked_up') THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO a FROM fulfillment.delivery_arrivals WHERE order_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF a.resolved_at IS NOT NULL THEN RETURN '409'::jsonb; END IF;
 IF a.acknowledged_at IS NULL THEN
  UPDATE fulfillment.delivery_arrivals SET acknowledged_at=clock_timestamp() WHERE order_id=target RETURNING * INTO a;
 END IF;
 RETURN fulfillment.arrival_json(a,'customer');
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.act(subject uuid, target_order bigint, expected bigint, action text, proof text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    task fulfillment.deliveries%ROWTYPE;
BEGIN
    -- Checkout locks the Person before the order. Match that order before
    -- checking receipt proof, even when the transition has not run yet.
    PERFORM 1 FROM identity.people p
    JOIN identity.identity_links l ON l.person_id = p.id
    WHERE l.provider_subject = subject FOR KEY SHARE OF p;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF action = 'receive' THEN
        PERFORM 1 FROM commerce.orders o JOIN identity.identity_links l ON l.person_id=o.customer_person_id
        WHERE o.id=target_order AND l.provider_subject=subject FOR UPDATE OF o FOR SHARE OF l;
        IF NOT FOUND THEN RETURN 0; END IF;
        SELECT * INTO task FROM fulfillment.deliveries WHERE order_id=target_order;
        -- A retry after commit is handled by the existing actor/revision event.
        IF task.stage = 'picked_up' THEN
            IF task.retry_after > clock_timestamp() THEN RETURN -1; END IF;
            IF task.handoff_code IS DISTINCT FROM proof THEN
                UPDATE fulfillment.deliveries SET retry_after=clock_timestamp()+interval '3 seconds'
                WHERE order_id=target_order;
                RETURN -1;
            END IF;
        END IF;
    END IF;
    RETURN fulfillment.transition(subject,target_order,expected,action,NULL);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.activate_vehicle_assignment(subject uuid, request_id uuid, expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    gate fulfillment.vehicle_assignment_activation;
    intent jsonb;
    replay jsonb;
    result jsonb;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'operator');
    IF actor IS NULL THEN RAISE EXCEPTION 'assignment operator grant required' USING ERRCODE = '42501'; END IF;
    IF expected_revision IS NULL OR expected_revision < 1 THEN
        RAISE EXCEPTION 'invalid expected revision' USING ERRCODE = '22023';
    END IF;
    intent := jsonb_build_object('revision', expected_revision);
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.va_cmd:' || actor::text || ':' || request_id::text, 0));
    replay := fulfillment.vehicle_assignment_replay(actor, request_id, 'activate_assignment', intent);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    -- Exclusive lock on activation gate serializes against all new assignments.
    SELECT * INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR UPDATE;
    IF gate.revision <> expected_revision THEN
        RAISE EXCEPTION 'activation revision conflict' USING ERRCODE = '40001';
    END IF;
    IF gate.active THEN
        result := jsonb_build_object('active', gate.active, 'revision', gate.revision);
        INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
        VALUES (actor, request_id, 'activate_assignment', intent, result);
        RETURN result;
    END IF;

    -- Require all three service policies to be published before activation.
    IF EXISTS (SELECT 1 FROM fulfillment.vehicle_service_policy_heads WHERE service IN ('store','ride','parcel') AND version = 0) THEN
        RAISE EXCEPTION 'all service policies must be published before activation' USING ERRCODE = '40001';
    END IF;

    -- Inventory active legacy tasks without taking task locks.
    INSERT INTO fulfillment.legacy_active_task_inventory(kind, task_id, captain_person_id)
    SELECT 'store', d.order_id, d.captain_id
    FROM fulfillment.deliveries d
    WHERE d.captain_id IS NOT NULL AND d.stage IN ('assigned', 'authorized', 'picked_up') AND d.reservation_id IS NULL
    ON CONFLICT (kind, task_id) DO NOTHING;

    INSERT INTO fulfillment.legacy_active_task_inventory(kind, task_id, captain_person_id)
    SELECT 'ride', r.id, r.captain_person_id
    FROM mobility.rides r
    WHERE r.captain_person_id IS NOT NULL AND r.status IN ('assigned', 'arrived', 'in_progress') AND r.reservation_id IS NULL
    ON CONFLICT (kind, task_id) DO NOTHING;

    INSERT INTO fulfillment.legacy_active_task_inventory(kind, task_id, captain_person_id)
    SELECT 'parcel', p.id, p.captain_person_id
    FROM logistics.parcel_requests p
    WHERE p.captain_person_id IS NOT NULL AND p.status IN ('accepted', 'in_transit', 'exception') AND p.reservation_id IS NULL
    ON CONFLICT (kind, task_id) DO NOTHING;

    UPDATE fulfillment.vehicle_assignment_activation
    SET active = true,
        revision = revision + 1,
        activated_by = actor,
        activated_at = clock_timestamp()
    WHERE id = 1
    RETURNING * INTO gate;

    result := jsonb_build_object('active', gate.active, 'revision', gate.revision);
    INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
    VALUES (actor, request_id, 'activate_assignment', intent, result);
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.advance_shopping_group(target bigint, reservation bigint) RETURNS bigint
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE next_revision bigint;
BEGIN
 IF NOT EXISTS (SELECT FROM fulfillment.shopping_group_items WHERE group_id=target
  AND state NOT IN ('cancelled','returned','delivered')) THEN
  PERFORM fulfillment.finish_vehicle_assignment('shopping',target,reservation,'closed');
  UPDATE fulfillment.shopping_groups SET state='closed',revision=revision+1
   WHERE id=target RETURNING revision INTO next_revision;
 ELSE
  UPDATE fulfillment.shopping_groups SET revision=revision+1 WHERE id=target RETURNING revision INTO next_revision;
 END IF;
 RETURN next_revision;
END;
$$;
-- +goose StatementEnd

CREATE TABLE fulfillment.delivery_arrivals (
    order_id bigint NOT NULL,
    captain_id bigint NOT NULL,
    arrived_at timestamp with time zone NOT NULL,
    alert_mode text NOT NULL,
    reminder_mode text NOT NULL,
    acknowledged_at timestamp with time zone,
    resolved_at timestamp with time zone,
    contact_case_id bigint,
    resolved_by bigint,
    resolution text,
    CONSTRAINT delivery_arrivals_alert_mode_check CHECK ((alert_mode = ANY (ARRAY['sound'::text, 'vibrate'::text, 'silent'::text]))),
    CONSTRAINT delivery_arrivals_check CHECK ((((resolved_at IS NULL) AND (resolved_by IS NULL) AND (resolution IS NULL)) OR ((resolved_at IS NOT NULL) AND (resolved_by IS NOT NULL) AND (resolution IS NOT NULL) AND ((char_length(resolution) >= 1) AND (char_length(resolution) <= 1000)) AND (resolution = btrim(resolution)) AND (resolution !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT delivery_arrivals_check1 CHECK (((acknowledged_at IS NULL) OR (acknowledged_at >= arrived_at))),
    CONSTRAINT delivery_arrivals_check2 CHECK (((resolved_at IS NULL) OR (resolved_at >= (arrived_at + '00:05:00'::interval)))),
    CONSTRAINT delivery_arrivals_reminder_mode_check CHECK ((reminder_mode = ANY (ARRAY['sound'::text, 'vibrate'::text, 'silent'::text])))
);

-- +goose StatementBegin
CREATE FUNCTION fulfillment.arrival_json(a fulfillment.delivery_arrivals, viewer text) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('orderId',a.order_id,'arrivedAt',a.arrived_at,
   'reminderAt',a.arrived_at+interval '2 minutes','deadlineAt',a.arrived_at+interval '5 minutes',
   'serverNow',greatest(statement_timestamp(),a.arrived_at),'acknowledgedAt',a.acknowledged_at,'resolvedAt',a.resolved_at,
   'alertMode',CASE WHEN viewer='customer' THEN a.alert_mode ELSE 'silent' END,
   'reminderMode',CASE WHEN viewer='customer' THEN a.reminder_mode ELSE 'silent' END,
   'escalationDue',a.acknowledged_at IS NULL AND a.resolved_at IS NULL AND
      statement_timestamp()>=a.arrived_at+interval '5 minutes',
   'resolution',CASE WHEN viewer='operator' THEN a.resolution END,
   'contactCaseId',CASE WHEN viewer='operator' THEN a.contact_case_id END);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.arrival_queue(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF NOT EXISTS(SELECT FROM identity.identity_links l JOIN operators.operators op ON op.person_id=l.person_id
  WHERE l.provider_subject=subject AND op.state='active') THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT a.* FROM fulfillment.delivery_arrivals a JOIN commerce.orders o ON o.id=a.order_id
  JOIN fulfillment.deliveries d ON d.order_id=a.order_id
  WHERE o.status='ready' AND d.stage='picked_up' AND a.acknowledged_at IS NULL AND a.resolved_at IS NULL
   AND a.arrived_at+interval '5 minutes'<=statement_timestamp() AND (before_id IS NULL OR a.order_id<before_id)
  ORDER BY a.order_id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(fulfillment.arrival_json(p::fulfillment.delivery_arrivals,'operator') ORDER BY p.order_id DESC)
  FROM (SELECT * FROM page ORDER BY order_id DESC LIMIT 50) p),'[]'::jsonb),
  'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd

CREATE TABLE fulfillment.assignment_documents (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    vehicle_id bigint,
    identity_revision bigint,
    doc_type text NOT NULL,
    doc_number text NOT NULL,
    expires_on date,
    state text DEFAULT 'pending'::text NOT NULL,
    review_note text,
    reviewed_by bigint,
    revision bigint DEFAULT 1 NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT assignment_documents_check CHECK (((vehicle_id IS NULL) = (identity_revision IS NULL))),
    CONSTRAINT assignment_documents_check1 CHECK (((doc_type = 'driver_license'::text) OR (vehicle_id IS NOT NULL))),
    CONSTRAINT assignment_documents_check2 CHECK (((state <> 'pending'::text) OR (review_note IS NULL))),
    CONSTRAINT assignment_documents_check3 CHECK (((state <> 'rejected'::text) OR (review_note IS NOT NULL))),
    CONSTRAINT assignment_documents_doc_number_check CHECK (((doc_number = btrim(doc_number)) AND ((char_length(doc_number) >= 1) AND (char_length(doc_number) <= 64)) AND (doc_number !~ '[[:cntrl:]]'::text))),
    CONSTRAINT assignment_documents_doc_type_check CHECK ((doc_type = ANY (ARRAY['driver_license'::text, 'vehicle_registration'::text, 'insurance'::text]))),
    CONSTRAINT assignment_documents_identity_revision_check CHECK (((identity_revision IS NULL) OR (identity_revision > 0))),
    CONSTRAINT assignment_documents_review_note_check CHECK (((review_note IS NULL) OR ((char_length(review_note) >= 1) AND (char_length(review_note) <= 240) AND (review_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT assignment_documents_revision_check CHECK ((revision > 0)),
    CONSTRAINT assignment_documents_state_check CHECK ((state = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text])))
);

-- +goose StatementBegin
CREATE FUNCTION fulfillment.assignment_document_json(d fulfillment.assignment_documents) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', d.id,
        'captainPersonId', d.captain_person_id,
        'vehicleId', d.vehicle_id,
        'identityRevision', d.identity_revision,
        'type', d.doc_type,
        'number', d.doc_number,
        'expiresOn', CASE WHEN d.expires_on IS NULL THEN NULL ELSE to_char(d.expires_on, 'YYYY-MM-DD') END,
        'state', d.state,
        'reviewNote', d.review_note,
        'revision', d.revision,
        'updatedAt', d.updated_at
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.begin_arrival(subject uuid, target bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; key uuid:=gen_random_uuid(); expiry timestamptz:=clock_timestamp()+interval '30 seconds';
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF person IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM commerce.orders WHERE id=target AND status='ready' FOR UPDATE;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=target AND captain_id=person AND stage='picked_up')
 THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM fulfillment.captains WHERE person_id=person AND active FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM commerce.orders WHERE id=target AND delivery_latitude IS NOT NULL AND delivery_longitude IS NOT NULL)
 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO fulfillment.arrival_challenges(order_id,captain_id,challenge_id,expires_at) VALUES(target,person,key,expiry)
 ON CONFLICT(order_id) DO UPDATE SET captain_id=excluded.captain_id,challenge_id=excluded.challenge_id,expires_at=excluded.expires_at;
 RETURN jsonb_build_object('challengeId',key,'expiresAt',expiry);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_maintenance_reminder(subject uuid, write_reminder boolean, expected bigint, due date) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE captain bigint; r fulfillment.captain_maintenance_reminders%ROWTYPE;
BEGIN
 SELECT c.person_id INTO captain FROM identity.identity_links l
 JOIN fulfillment.captains c ON c.person_id=l.person_id AND c.active
 WHERE l.provider_subject=subject FOR SHARE OF l,c;
 IF captain IS NULL OR NOT EXISTS(SELECT FROM fulfillment.captain_vehicles WHERE captain_person_id=captain) THEN RETURN NULL; END IF;
 IF write_reminder IS NULL THEN RETURN '400'::jsonb; END IF;
 IF write_reminder THEN
  IF expected IS NULL OR expected<0 OR (due IS NOT NULL AND due NOT BETWEEN DATE '1900-01-01' AND DATE '2090-12-31')
   THEN RETURN '400'::jsonb; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain.reminder:'||captain::text,0));
 END IF;
 SELECT * INTO r FROM fulfillment.captain_maintenance_reminders WHERE captain_person_id=captain;
 IF write_reminder THEN
  IF coalesce(r.revision,0)<>expected THEN
   -- Repeating the same change after a lost response has no additional effect.
   IF r.revision IS DISTINCT FROM expected+1 OR r.next_due IS DISTINCT FROM due THEN RETURN '409'::jsonb; END IF;
  ELSIF r.revision IS NULL THEN
   INSERT INTO fulfillment.captain_maintenance_reminders VALUES(captain,due,1) RETURNING * INTO r;
  ELSIF r.next_due IS DISTINCT FROM due THEN
   UPDATE fulfillment.captain_maintenance_reminders SET next_due=due,revision=revision+1
    WHERE captain_person_id=captain RETURNING * INTO r;
  END IF;
 END IF;
 RETURN jsonb_build_object('captainPersonId',captain,'revision',coalesce(r.revision,0),
  'nextDue',to_char(r.next_due,'YYYY-MM-DD'));
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_vehicle_inspections(subject uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT CASE WHEN NOT EXISTS (
        SELECT 1 FROM identity.identity_links l JOIN fulfillment.captains c ON c.person_id = l.person_id
        WHERE l.provider_subject = subject
    ) THEN NULL ELSE coalesce((
        SELECT jsonb_agg(fulfillment.inspection_report_json(r::fulfillment.vehicle_inspection_reports) ORDER BY r.reported_at DESC, r.id DESC)
        FROM (
            SELECT i.* FROM fulfillment.vehicle_inspection_reports i
            JOIN identity.identity_links l ON l.person_id = i.captain_person_id
            WHERE l.provider_subject = subject ORDER BY i.reported_at DESC, i.id DESC LIMIT 50
        ) r
    ), '[]'::jsonb) END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_vehicle_inspections_before(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    anchor timestamptz;
BEGIN
    SELECT c.person_id INTO cap_id FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id=l.person_id
    WHERE l.provider_subject=subject;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT reported_at INTO anchor FROM fulfillment.vehicle_inspection_reports
    WHERE id=before_id AND captain_person_id=cap_id;
    IF NOT FOUND THEN RETURN NULL; END IF;
    RETURN coalesce((
        SELECT jsonb_agg(fulfillment.inspection_report_json(r::fulfillment.vehicle_inspection_reports)
                         ORDER BY r.reported_at DESC, r.id DESC)
        FROM (
            SELECT * FROM fulfillment.vehicle_inspection_reports
            WHERE captain_person_id=cap_id AND (reported_at,id)<(anchor,before_id)
            ORDER BY reported_at DESC,id DESC LIMIT 50
        ) r
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.captain_vehicle_safety_holds(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    RETURN coalesce((
        SELECT jsonb_agg(fulfillment.vehicle_safety_hold_json(h) ORDER BY (h.released_at IS NULL) DESC, h.id DESC)
        FROM (
            SELECT * FROM fulfillment.vehicle_safety_holds
            WHERE captain_person_id = cap_id
            ORDER BY (released_at IS NULL) DESC, id DESC
            LIMIT 100
        ) h
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.capture_pickup_location() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    INSERT INTO fulfillment.pickup_locations(order_id,store_name,city,address)
    SELECT NEW.order_id,s.name,s.city,s.address
    FROM commerce.orders o JOIN merchants.direct_stores s ON s.id=o.store_id
    WHERE o.id=NEW.order_id AND char_length(s.name) BETWEEN 1 AND 100
      AND char_length(s.city) BETWEEN 1 AND 100 AND char_length(s.address) BETWEEN 1 AND 240
      AND s.name=btrim(s.name) AND s.city=btrim(s.city) AND s.address=btrim(s.address)
      AND s.name !~ '[[:cntrl:]]' AND s.city !~ '[[:cntrl:]]' AND s.address !~ '[[:cntrl:]]';
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

CREATE TABLE fulfillment.registered_vehicles (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    vehicle_type text NOT NULL,
    plate_number text NOT NULL,
    make_model text NOT NULL,
    color text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    identity_revision bigint DEFAULT 1 NOT NULL,
    verification_state text DEFAULT 'pending'::text NOT NULL,
    review_note text,
    identity_namespace text,
    identity_reference text,
    canonical_vehicle_id bigint,
    legacy_captain_id bigint,
    legacy_revision bigint,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT registered_vehicles_check CHECK (((identity_namespace IS NULL) = (identity_reference IS NULL))),
    CONSTRAINT registered_vehicles_check1 CHECK (((legacy_captain_id IS NULL) = (legacy_revision IS NULL))),
    CONSTRAINT registered_vehicles_check2 CHECK (((legacy_captain_id IS NULL) OR (legacy_captain_id = captain_person_id))),
    CONSTRAINT registered_vehicles_check3 CHECK (((verification_state = 'duplicate'::text) = (canonical_vehicle_id IS NOT NULL))),
    CONSTRAINT registered_vehicles_check4 CHECK (((canonical_vehicle_id IS NULL) OR (canonical_vehicle_id <> id))),
    CONSTRAINT registered_vehicles_check5 CHECK (((verification_state <> 'verified'::text) OR (identity_reference IS NOT NULL))),
    CONSTRAINT registered_vehicles_color_check CHECK (((color = btrim(color)) AND ((char_length(color) >= 1) AND (char_length(color) <= 40)) AND (color !~ '[[:cntrl:]]'::text))),
    CONSTRAINT registered_vehicles_identity_reference_check CHECK ((identity_reference ~ '^[A-Z0-9]{1,160}$'::text)),
    CONSTRAINT registered_vehicles_identity_revision_check CHECK ((identity_revision > 0)),
    CONSTRAINT registered_vehicles_make_model_check CHECK (((make_model = btrim(make_model)) AND ((char_length(make_model) >= 1) AND (char_length(make_model) <= 80)) AND (make_model !~ '[[:cntrl:]]'::text))),
    CONSTRAINT registered_vehicles_plate_number_check CHECK (((plate_number = btrim(plate_number)) AND ((char_length(plate_number) >= 1) AND (char_length(plate_number) <= 32)) AND (plate_number !~ '[[:cntrl:]]'::text))),
    CONSTRAINT registered_vehicles_review_note_check CHECK (((review_note IS NULL) OR ((char_length(review_note) >= 1) AND (char_length(review_note) <= 240) AND (review_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT registered_vehicles_revision_check CHECK ((revision > 0)),
    CONSTRAINT registered_vehicles_vehicle_type_check CHECK ((vehicle_type = ANY (ARRAY['bicycle'::text, 'motorcycle'::text, 'car'::text, 'van'::text]))),
    CONSTRAINT registered_vehicles_verification_state_check CHECK ((verification_state = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text, 'duplicate'::text])))
);

-- +goose StatementBegin
CREATE FUNCTION fulfillment.check_vehicle_assignment_policy(service_name text, v fulfillment.registered_vehicles, ride_class text DEFAULT NULL::text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM pg_advisory_xact_lock_shared(81312,1);
 PERFORM 1 FROM fulfillment.vehicle_service_policy_heads WHERE service=service_name FOR SHARE;
 RETURN fulfillment.vehicle_assignment_policy_snapshot(service_name,v,ride_class);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.claim_with_vehicle(subject uuid, target_order bigint, expected bigint, vehicle_id bigint, selection_revision bigint, identity_revision bigint) RETURNS bigint
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT fulfillment.transition_with_vehicle(subject, target_order, expected, 'claim', NULL,
        vehicle_id, selection_revision, identity_revision);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.clear_finished_location() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF NEW.stage NOT IN ('authorized','picked_up') OR NEW.captain_id IS DISTINCT FROM OLD.captain_id THEN
      DELETE FROM fulfillment.live_locations WHERE order_id=NEW.order_id;
      DELETE FROM fulfillment.location_sessions WHERE order_id=NEW.order_id;
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.clear_live_location(subject uuid, target bigint) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint;
BEGIN
    SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
    IF person IS NULL THEN RETURN 404; END IF;
    PERFORM 1 FROM commerce.orders WHERE id=target FOR UPDATE;
    PERFORM fulfillment.revoke_location_session(order_id,captain_id,session_id)
      FROM fulfillment.location_sessions WHERE order_id=target AND captain_id=person;
    DELETE FROM fulfillment.live_locations WHERE order_id=target AND captain_id=person;
    DELETE FROM fulfillment.location_sessions WHERE order_id=target AND captain_id=person;
    RETURN 200;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.clear_live_location_session(subject uuid, target bigint, session_key uuid) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; task fulfillment.deliveries%ROWTYPE;
BEGIN
    IF session_key IS NULL OR session_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN 400; END IF;
    SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
    IF person IS NULL THEN RETURN 404; END IF;
    PERFORM 1 FROM commerce.orders WHERE id=target AND status='ready' FOR UPDATE;
    IF NOT FOUND THEN RETURN 200; END IF;
    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id=target;
    IF task.captain_id IS DISTINCT FROM person OR task.stage NOT IN ('authorized','picked_up') THEN RETURN 200; END IF;
    PERFORM fulfillment.revoke_location_session(target,person,session_key);
    DELETE FROM fulfillment.live_locations l USING fulfillment.location_sessions s
      WHERE l.order_id=target AND s.order_id=l.order_id AND l.captain_id=person
        AND s.captain_id=person AND s.session_id=session_key;
    DELETE FROM fulfillment.location_sessions
      WHERE order_id=target AND captain_id=person AND session_id=session_key;
    RETURN 200;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.eligible_store_vehicle(p_captain bigint) RETURNS TABLE(vehicle_id bigint, selection_revision bigint, identity_revision bigint, vehicle_type text)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    sel fulfillment.vehicle_registry_selections;
    v fulfillment.registered_vehicles;
BEGIN
    PERFORM pg_advisory_xact_lock_shared(81312, 1);
    SELECT * INTO sel FROM fulfillment.vehicle_registry_selections WHERE captain_person_id = p_captain;
    IF NOT FOUND OR sel.vehicle_id IS NULL THEN RETURN; END IF;
    SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = sel.vehicle_id;
    IF NOT FOUND OR v.captain_person_id <> p_captain OR v.verification_state <> 'verified' THEN RETURN; END IF;
    IF EXISTS (SELECT FROM fulfillment.registered_vehicle_holds h WHERE h.vehicle_id = v.id AND h.released_at IS NULL)
       OR EXISTS (SELECT FROM fulfillment.vehicle_safety_holds h WHERE h.captain_person_id = p_captain AND h.released_at IS NULL)
       OR EXISTS (SELECT FROM fulfillment.legacy_active_task_inventory i WHERE i.captain_person_id = p_captain AND i.resolved_at IS NULL)
       OR EXISTS (SELECT FROM fulfillment.vehicle_assignment_reservations r WHERE r.captain_person_id = p_captain AND r.released_at IS NULL)
    THEN RETURN; END IF;
    BEGIN
        PERFORM fulfillment.check_vehicle_assignment_policy('store', v, NULL);
    EXCEPTION WHEN serialization_failure THEN RETURN;
    END;
    RETURN QUERY SELECT v.id, sel.revision, v.identity_revision, v.vehicle_type;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.fence_suspended_location() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF OLD.active AND NOT NEW.active THEN
        NEW.location_revoked_at:=clock_timestamp();
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.finish_vehicle_assignment(task_kind text, p_task_id bigint, p_reservation_id bigint, p_outcome text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    res fulfillment.vehicle_assignment_reservations;
    norm_outcome text := btrim(coalesce(p_outcome, ''));
BEGIN
    IF p_reservation_id IS NULL THEN
        -- Legacy task without reservation: mark inventory resolved if present.
        UPDATE fulfillment.legacy_active_task_inventory
        SET resolved_at = clock_timestamp()
        WHERE kind = task_kind AND task_id = p_task_id AND resolved_at IS NULL;
        RETURN;
    END IF;
    IF char_length(norm_outcome) NOT BETWEEN 1 AND 64 THEN
        RAISE EXCEPTION 'invalid release outcome' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO res FROM fulfillment.vehicle_assignment_reservations
    WHERE id = p_reservation_id FOR UPDATE;
    IF NOT FOUND OR res.kind <> task_kind OR res.task_id <> p_task_id THEN
        RAISE EXCEPTION 'reservation mismatch' USING ERRCODE = '40001';
    END IF;
    IF res.released_at IS NOT NULL THEN
        IF res.release_outcome <> norm_outcome THEN
            RAISE EXCEPTION 'conflicting reservation release outcome' USING ERRCODE = '40001';
        END IF;
        RETURN;
    END IF;
    UPDATE fulfillment.vehicle_assignment_reservations
    SET released_at = clock_timestamp(), release_outcome = norm_outcome
    WHERE id = p_reservation_id;
END;
$$;
-- +goose StatementEnd

CREATE TABLE fulfillment.vehicle_fuel_reports (
    id bigint NOT NULL,
    request_id uuid NOT NULL,
    operator_person_id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    vehicle_revision bigint NOT NULL,
    vehicle_type text NOT NULL,
    plate_number text NOT NULL,
    make_model text NOT NULL,
    fuel_type text NOT NULL,
    volume_ml bigint NOT NULL,
    odometer_km bigint NOT NULL,
    fueled_on date NOT NULL,
    reference text NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_fuel_reports_fuel_type_check CHECK ((fuel_type = ANY (ARRAY['petrol'::text, 'diesel'::text, 'other'::text]))),
    CONSTRAINT vehicle_fuel_reports_odometer_km_check CHECK (((odometer_km >= 0) AND (odometer_km <= 10000000))),
    CONSTRAINT vehicle_fuel_reports_reference_check CHECK (((char_length(reference) >= 1) AND (char_length(reference) <= 120) AND (reference = btrim(reference)) AND (reference !~ '[[:cntrl:]]'::text))),
    CONSTRAINT vehicle_fuel_reports_vehicle_revision_check CHECK ((vehicle_revision > 0)),
    CONSTRAINT vehicle_fuel_reports_vehicle_type_check CHECK ((vehicle_type = ANY (ARRAY['bicycle'::text, 'motorcycle'::text, 'car'::text, 'van'::text]))),
    CONSTRAINT vehicle_fuel_reports_volume_ml_check CHECK (((volume_ml >= 1) AND (volume_ml <= 1000000000)))
);

-- +goose StatementBegin
CREATE FUNCTION fulfillment.fuel_report_json(r fulfillment.vehicle_fuel_reports) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',r.id,'requestId',r.request_id,'operatorPersonId',r.operator_person_id,
 'captainPersonId',r.captain_person_id,'vehicleRevision',r.vehicle_revision,'vehicleType',r.vehicle_type,
 'plateNumber',r.plate_number,'makeModel',r.make_model,'fuelType',r.fuel_type,'volumeMl',r.volume_ml,
 'odometerKm',r.odometer_km,'fueledOn',to_char(r.fueled_on,'YYYY-MM-DD'),'reference',r.reference,'recordedAt',r.recorded_at);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_captain_vehicle(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    row_out fulfillment.captain_vehicles;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT * INTO row_out FROM fulfillment.captain_vehicles WHERE captain_person_id = cap_id;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    RETURN fulfillment.vehicle_json(row_out);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_captain_vehicle_assignment_context(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    gate fulfillment.vehicle_assignment_activation;
    sel fulfillment.vehicle_registry_selections;
    v fulfillment.registered_vehicles;
BEGIN
    cap_id := fulfillment.vehicle_registry_captain(subject, false);
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    SELECT * INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id = 1;
    SELECT * INTO sel FROM fulfillment.vehicle_registry_selections WHERE captain_person_id = cap_id;
    IF sel.vehicle_id IS NOT NULL THEN
        SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = sel.vehicle_id;
    END IF;
    RETURN jsonb_build_object(
        'active', gate.active,
        'revision', gate.revision,
        'selection', jsonb_build_object(
            'vehicleId', sel.vehicle_id,
            'revision', coalesce(sel.revision, 0)
        ),
        'identityRevision', v.identity_revision
    );
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_captain_vehicle_service_policy(subject uuid, service_name text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE cap_id bigint;
BEGIN
    cap_id := fulfillment.vehicle_registry_captain(subject, false);
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    IF service_name NOT IN ('store', 'ride', 'parcel', 'shopping') THEN
        RAISE EXCEPTION 'invalid service' USING ERRCODE = '22023';
    END IF;
    RETURN fulfillment.vehicle_service_policy_json(service_name);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_operator_vehicle_service_policy(subject uuid, service_name text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'policy');
    IF actor IS NULL THEN RAISE EXCEPTION 'policy publisher grant required' USING ERRCODE = '42501'; END IF;
    IF service_name NOT IN ('store', 'ride', 'parcel', 'shopping') THEN
        RAISE EXCEPTION 'invalid service' USING ERRCODE = '22023';
    END IF;
    RETURN fulfillment.vehicle_service_policy_json(service_name);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_vehicle_assignment_activation(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    gate fulfillment.vehicle_assignment_activation;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'operator');
    IF actor IS NULL THEN RAISE EXCEPTION 'assignment operator grant required' USING ERRCODE = '42501'; END IF;
    SELECT * INTO gate FROM fulfillment.vehicle_assignment_activation WHERE id = 1;
    RETURN jsonb_build_object('active', gate.active, 'revision', gate.revision);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.guard_captain_assignment() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF TG_OP='UPDATE' AND NEW.assignment_fenced IS DISTINCT FROM OLD.assignment_fenced THEN
  RAISE EXCEPTION 'assignment fence cannot be changed' USING ERRCODE='23514';
 END IF;
 IF NEW.stage NOT IN ('assigned','authorized','picked_up') THEN RETURN NEW; END IF;
 IF TG_OP='UPDATE' THEN
  IF OLD.captain_id IS NOT DISTINCT FROM NEW.captain_id
   AND OLD.stage IN ('assigned','authorized','picked_up') THEN RETURN NEW; END IF;
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_assignment:'||NEW.captain_id::text,0));
 IF EXISTS (SELECT FROM fulfillment.deliveries d WHERE d.captain_id=NEW.captain_id
   AND d.stage IN ('assigned','authorized','picked_up') AND d.order_id<>NEW.order_id) THEN
  RAISE EXCEPTION 'Captain has an active assignment' USING ERRCODE='23505';
 END IF;
 NEW.assignment_fenced:=true;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.guard_reserved_vehicle_identity() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF (NEW.vehicle_type, NEW.plate_number, NEW.make_model)
       IS DISTINCT FROM (OLD.vehicle_type, OLD.plate_number, OLD.make_model) THEN
        IF EXISTS (
            SELECT 1 FROM fulfillment.vehicle_assignment_reservations r
            WHERE r.vehicle_id = OLD.id AND r.released_at IS NULL
        ) THEN
            RAISE EXCEPTION 'vehicle identity is locked by an active assignment' USING ERRCODE = '40001';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.guard_shopping_custody() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NEW.state IS NOT DISTINCT FROM OLD.state THEN RETURN NEW; END IF;
 IF NEW.state='grouped_assigned' AND NOT EXISTS (
  SELECT FROM fulfillment.shopping_group_items i JOIN fulfillment.shopping_groups g ON g.id=i.group_id
  JOIN fulfillment.vehicle_assignment_reservations v ON v.id=g.reservation_id AND v.released_at IS NULL
  WHERE i.request_id=NEW.id AND i.state='at_hub' AND g.state='accepted'
   AND v.kind='shopping' AND v.task_id=g.id AND i.request_revision+1=NEW.revision
 ) THEN RAISE EXCEPTION 'Verified group assignment required' USING ERRCODE='40001'; END IF;
 IF NEW.state='delivered' AND NOT EXISTS (
  SELECT FROM fulfillment.shopping_group_items i WHERE i.request_id=NEW.id AND i.state='delivered'
 ) THEN RAISE EXCEPTION 'Verified delivery required' USING ERRCODE='40001'; END IF;
 IF NEW.state='legacy_delivery_confirmed' AND NOT EXISTS (SELECT FROM fulfillment.shopping_legacy_custody l WHERE l.request_id=NEW.id
  AND l.old_state='delivered' AND l.resolution_kind='customer' AND l.resolved_at IS NOT NULL)
 THEN RAISE EXCEPTION 'Customer attestation required' USING ERRCODE='40001'; END IF;
 IF NEW.state='legacy_hub_unverified' AND NOT EXISTS (SELECT FROM fulfillment.shopping_legacy_custody l
  WHERE l.request_id=NEW.id AND l.resolution_kind='hub' AND l.resolved_at IS NOT NULL)
 THEN RAISE EXCEPTION 'Hub attestation required' USING ERRCODE='40001'; END IF;
 IF OLD.state IN ('grouped_assigned','group_assignment_unverified','delivery_unverified') AND NEW.state='received_hub' AND NOT EXISTS (
  SELECT FROM fulfillment.shopping_group_items i WHERE i.request_id=NEW.id AND i.state IN ('cancelled','returned')
    AND i.request_revision+2=NEW.revision
 ) AND NOT EXISTS (
  SELECT FROM fulfillment.shopping_legacy_custody l WHERE l.request_id=NEW.id AND l.resolution_kind='hub' AND l.resolved_at IS NOT NULL
 ) THEN RAISE EXCEPTION 'Physical possession required' USING ERRCODE='40001'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.guard_vehicle_assignment_task() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    v_task_kind text;
    v_task_id bigint;
    v_captain bigint;
    v_previous_captain bigint;
    v_reservation bigint;
    v_previous_reservation bigint;
    v_task_revision bigint;
    v_is_active boolean;
    v_was_active boolean := false;
    v_gate_active boolean;
BEGIN
    IF TG_TABLE_NAME = 'deliveries' THEN
        v_task_kind := 'store'; v_task_id := NEW.order_id; v_captain := NEW.captain_id;
        v_reservation := NEW.reservation_id;
        v_is_active := NEW.stage IN ('assigned', 'authorized', 'picked_up');
        IF TG_OP = 'UPDATE' THEN
            v_was_active := OLD.stage IN ('assigned', 'authorized', 'picked_up');
            v_previous_captain := OLD.captain_id; v_previous_reservation := OLD.reservation_id;
        END IF;
    ELSIF TG_TABLE_NAME = 'rides' THEN
        v_task_kind := 'ride'; v_task_id := NEW.id; v_captain := NEW.captain_person_id;
        v_reservation := NEW.reservation_id; v_task_revision := NEW.revision;
        v_is_active := NEW.status IN ('assigned', 'arrived', 'in_progress');
        IF TG_OP = 'UPDATE' THEN
            v_was_active := OLD.status IN ('assigned', 'arrived', 'in_progress');
            v_previous_captain := OLD.captain_person_id; v_previous_reservation := OLD.reservation_id;
        END IF;
    ELSE
        v_task_kind := 'parcel'; v_task_id := NEW.id; v_captain := NEW.captain_person_id;
        v_reservation := NEW.reservation_id; v_task_revision := NEW.revision;
        v_is_active := NEW.status IN ('accepted', 'in_transit', 'exception');
        IF TG_OP = 'UPDATE' THEN
            v_was_active := OLD.status IN ('accepted', 'in_transit', 'exception');
            v_previous_captain := OLD.captain_person_id; v_previous_reservation := OLD.reservation_id;
        END IF;
    END IF;
    IF v_is_active AND v_captain IS NOT NULL AND
       (NOT v_was_active OR v_captain IS DISTINCT FROM v_previous_captain) THEN
        PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_assignment:'||v_captain::text,0));
        IF EXISTS (SELECT FROM fulfillment.shopping_legacy_custody
            WHERE person_id=v_captain AND old_state IN ('grouped_assigned','delivered') AND resolved_at IS NULL) THEN
            RAISE EXCEPTION 'Captain has unresolved shopping custody' USING ERRCODE='40001';
        END IF;
    END IF;
    SELECT active INTO v_gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    IF NOT v_gate_active THEN RETURN NEW; END IF;
    IF v_was_active THEN
        IF v_is_active AND (v_captain, v_reservation) IS DISTINCT FROM (v_previous_captain, v_previous_reservation) THEN
            RAISE EXCEPTION 'active assignment binding cannot change' USING ERRCODE = '40001';
        END IF;
        IF NOT v_is_active THEN
            IF v_previous_reservation IS NOT NULL THEN
                IF NOT EXISTS (SELECT FROM fulfillment.vehicle_assignment_reservations r
                    WHERE r.id = v_previous_reservation AND r.kind = v_task_kind AND r.task_id = v_task_id
                      AND r.captain_person_id = v_previous_captain AND r.released_at IS NOT NULL) THEN
                    RAISE EXCEPTION 'assignment must be released before leaving custody' USING ERRCODE = '40001';
                END IF;
            ELSIF NOT EXISTS (SELECT FROM fulfillment.legacy_active_task_inventory i
                WHERE i.kind = v_task_kind AND i.task_id = v_task_id
                  AND i.captain_person_id = v_previous_captain AND i.resolved_at IS NOT NULL) THEN
                RAISE EXCEPTION 'legacy assignment must be resolved' USING ERRCODE = '40001';
            END IF;
            RETURN NEW;
        END IF;
        IF v_previous_reservation IS NULL AND EXISTS (
            SELECT FROM fulfillment.legacy_active_task_inventory i WHERE i.kind = v_task_kind
              AND i.task_id = v_task_id AND i.captain_person_id = v_captain AND i.resolved_at IS NULL
        ) THEN RETURN NEW; END IF;
    ELSIF NOT v_is_active THEN
        RETURN NEW;
    END IF;
    IF v_task_kind = 'store' THEN
        SELECT revision + 1 INTO v_task_revision FROM commerce.orders WHERE id = v_task_id;
    END IF;
    IF v_reservation IS NULL OR NOT EXISTS (
        SELECT FROM fulfillment.vehicle_assignment_reservations r
        WHERE r.id = v_reservation AND r.kind = v_task_kind AND r.task_id = v_task_id
          AND r.captain_person_id = v_captain AND r.released_at IS NULL
          AND (v_was_active OR r.claim_revision = v_task_revision)
    ) THEN
        RAISE EXCEPTION 'active assignment requires a matching vehicle reservation' USING ERRCODE = '40001';
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

CREATE TABLE fulfillment.vehicle_inspection_reports (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    request_id uuid NOT NULL,
    vehicle_revision bigint NOT NULL,
    vehicle_type text NOT NULL,
    plate_number text NOT NULL,
    make_model text NOT NULL,
    findings text NOT NULL,
    notes text NOT NULL,
    reported_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_inspection_reports_check CHECK (((char_length(notes) <= 500) AND ((findings <> 'reported'::text) OR (notes <> ''::text)))),
    CONSTRAINT vehicle_inspection_reports_findings_check CHECK ((findings = ANY (ARRAY['none'::text, 'reported'::text]))),
    CONSTRAINT vehicle_inspection_reports_vehicle_revision_check CHECK ((vehicle_revision > 0)),
    CONSTRAINT vehicle_inspection_reports_vehicle_type_check CHECK ((vehicle_type = ANY (ARRAY['bicycle'::text, 'motorcycle'::text, 'car'::text, 'van'::text])))
);

-- +goose StatementBegin
CREATE FUNCTION fulfillment.inspection_report_json(r fulfillment.vehicle_inspection_reports) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', r.id, 'captainPersonId', r.captain_person_id, 'requestId', r.request_id,
        'vehicleRevision', r.vehicle_revision, 'vehicleType', r.vehicle_type,
        'plateNumber', r.plate_number, 'makeModel', r.make_model,
        'findings', r.findings, 'notes', r.notes, 'reportedAt', r.reported_at
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.invalidate_vehicle_document_reviews() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF (OLD.vehicle_type, OLD.plate_number, OLD.make_model)
       IS DISTINCT FROM (NEW.vehicle_type, NEW.plate_number, NEW.make_model) THEN
        INSERT INTO fulfillment.vehicle_document_review_history
            (captain_person_id, doc_type, previous_state, previous_note, previous_revision, vehicle_revision, reason)
        SELECT d.captain_person_id, d.doc_type, d.verification_state, d.review_note, d.revision, OLD.revision, 'vehicle_changed'
        FROM fulfillment.captain_vehicle_documents d
        WHERE d.captain_person_id = NEW.captain_person_id AND d.doc_type IN ('vehicle_registration', 'insurance');

        UPDATE fulfillment.captain_vehicle_documents
        SET verification_state = 'pending', review_note = '', revision = revision + 1, updated_at = clock_timestamp()
        WHERE captain_person_id = NEW.captain_person_id AND doc_type IN ('vehicle_registration', 'insurance');
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

CREATE TABLE fulfillment.legacy_vehicle_hold_bindings (
    legacy_hold_id bigint NOT NULL,
    vehicle_id bigint NOT NULL,
    identity_revision bigint NOT NULL,
    note text NOT NULL,
    reconciled_by bigint NOT NULL,
    reconciled_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT legacy_vehicle_hold_bindings_identity_revision_check CHECK ((identity_revision > 0)),
    CONSTRAINT legacy_vehicle_hold_bindings_note_check CHECK (((char_length(note) >= 1) AND (char_length(note) <= 500) AND (note = btrim(note)) AND (note !~ '[[:cntrl:]]'::text)))
);

-- +goose StatementBegin
CREATE FUNCTION fulfillment.legacy_vehicle_hold_binding_json(b fulfillment.legacy_vehicle_hold_bindings) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'legacyHoldId', b.legacy_hold_id,
        'vehicleId', b.vehicle_id,
        'identityRevision', b.identity_revision,
        'note', b.note,
        'reconciledAt', b.reconciled_at
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_captain_assignment_documents(subject uuid, p_vehicle_id bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    items jsonb;
    has_more boolean;
BEGIN
    cap_id := fulfillment.vehicle_registry_captain(subject, false);
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    IF p_vehicle_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM fulfillment.registered_vehicles v WHERE v.id = p_vehicle_id AND v.captain_person_id = cap_id
    ) THEN
        RETURN jsonb_build_object('items', '[]'::jsonb, 'more', false);
    END IF;
    SELECT coalesce(jsonb_agg(fulfillment.assignment_document_json(item) ORDER BY id DESC) FILTER (WHERE rn <= 50), '[]'::jsonb),
           count(*) > 50
    INTO items, has_more
    FROM (
        SELECT d AS item, d.id, row_number() OVER (ORDER BY d.id DESC) AS rn
        FROM fulfillment.assignment_documents d
        WHERE d.captain_person_id = cap_id
          AND (p_vehicle_id IS NULL OR d.vehicle_id = p_vehicle_id)
          AND (before_id IS NULL OR d.id < before_id)
        ORDER BY d.id DESC LIMIT 51
    ) page;
    RETURN jsonb_build_object('items', items, 'more', has_more);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_captain_registered_vehicle_holds(subject uuid, p_vehicle_id bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    items jsonb;
    has_more boolean;
BEGIN
    cap_id := fulfillment.vehicle_registry_captain(subject, false);
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    IF NOT EXISTS (
        SELECT 1 FROM fulfillment.registered_vehicles v WHERE v.id = p_vehicle_id AND v.captain_person_id = cap_id
    ) THEN RETURN NULL; END IF;
    SELECT coalesce(jsonb_agg(fulfillment.registered_vehicle_hold_json(item) ORDER BY id DESC) FILTER (WHERE rn <= 50), '[]'::jsonb),
           count(*) > 50
    INTO items, has_more
    FROM (
        SELECT h AS item, h.id, row_number() OVER (ORDER BY h.id DESC) AS rn
        FROM fulfillment.registered_vehicle_holds h
        WHERE h.vehicle_id = p_vehicle_id AND (before_id IS NULL OR h.id < before_id)
        ORDER BY h.id DESC LIMIT 51
    ) page;
    RETURN jsonb_build_object('items', items, 'more', has_more);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_captain_vehicle_documents(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN coalesce((
        SELECT jsonb_agg(
            fulfillment.vehicle_document_json(d)
            ORDER BY d.doc_type ASC
        )
        FROM fulfillment.captain_vehicle_documents d
        WHERE d.captain_person_id = cap_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_operator_assignment_documents(subject uuid, p_captain_id bigint, p_vehicle_id bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    items jsonb;
    has_more boolean;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'document_reviewer');
    IF actor IS NULL THEN RAISE EXCEPTION 'document reviewer grant required' USING ERRCODE = '42501'; END IF;
    SELECT coalesce(jsonb_agg(fulfillment.assignment_document_json(item) ORDER BY id DESC) FILTER (WHERE rn <= 50), '[]'::jsonb),
           count(*) > 50
    INTO items, has_more
    FROM (
        SELECT d AS item, d.id, row_number() OVER (ORDER BY d.id DESC) AS rn
        FROM fulfillment.assignment_documents d
        WHERE (p_captain_id IS NULL OR d.captain_person_id = p_captain_id)
          AND (p_vehicle_id IS NULL OR d.vehicle_id = p_vehicle_id)
          AND (before_id IS NULL OR d.id < before_id)
        ORDER BY d.id DESC LIMIT 51
    ) page;
    RETURN jsonb_build_object('items', items, 'more', has_more);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_operator_registered_vehicle_holds(subject uuid, p_vehicle_id bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    items jsonb;
    has_more boolean;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'safety');
    IF actor IS NULL THEN RAISE EXCEPTION 'safety officer grant required' USING ERRCODE = '42501'; END IF;
    SELECT coalesce(jsonb_agg(fulfillment.registered_vehicle_hold_json(item) ORDER BY id DESC) FILTER (WHERE rn <= 50), '[]'::jsonb),
           count(*) > 50
    INTO items, has_more
    FROM (
        SELECT h AS item, h.id, row_number() OVER (ORDER BY h.id DESC) AS rn
        FROM fulfillment.registered_vehicle_holds h
        WHERE h.vehicle_id = p_vehicle_id AND (before_id IS NULL OR h.id < before_id)
        ORDER BY h.id DESC LIMIT 51
    ) page;
    RETURN jsonb_build_object('items', items, 'more', has_more);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_registered_vehicles(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; result jsonb; selection jsonb;
BEGIN
 IF before_id IS NOT NULL AND before_id NOT BETWEEN 1 AND 9007199254740991 THEN
    RAISE EXCEPTION 'invalid cursor' USING ERRCODE='22023';
 END IF;
 actor:=fulfillment.vehicle_registry_captain(subject,false);
 IF actor IS NULL THEN RETURN NULL; END IF;
 PERFORM pg_advisory_xact_lock_shared(81312,1);
 SELECT jsonb_build_object('vehicleId',vehicle_id,'revision',revision) INTO selection
 FROM fulfillment.vehicle_registry_selections WHERE captain_person_id=actor;
 IF selection IS NULL THEN selection:=jsonb_build_object('vehicleId',NULL,'revision',0); END IF;
 WITH page AS MATERIALIZED (
    SELECT v AS vehicle,v.id FROM fulfillment.registered_vehicles v
    WHERE v.captain_person_id=actor AND (before_id IS NULL OR v.id<before_id)
    ORDER BY v.id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((
    SELECT jsonb_agg(fulfillment.registered_vehicle_json(p.vehicle,false) ORDER BY p.id DESC)
    FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p
 ),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page),'selection',selection) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_store_bthwani_candidates(subject uuid, target_store bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    owner_person bigint;
    gate_active boolean;
    candidate record;
    eligible record;
    items jsonb := '[]'::jsonb;
    selected_type text;
BEGIN
    SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject = subject;
    IF actor IS NULL OR target_store IS NULL THEN RETURN NULL; END IF;
    SELECT m.person_id INTO owner_person FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id WHERE so.store_id = target_store AND m.state = 'active';
    IF owner_person IS DISTINCT FROM actor OR NOT EXISTS (
        SELECT FROM identity.store_access_grants WHERE store_id = target_store AND person_id = actor AND revoked_at IS NULL
    ) THEN RETURN NULL; END IF;
    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    FOR candidate IN
        SELECT c.person_id, c.available_until, v.vehicle_type
        FROM fulfillment.captains c LEFT JOIN fulfillment.captain_vehicles v ON v.captain_person_id = c.person_id
        WHERE c.active AND c.person_id <> owner_person AND c.available_until > clock_timestamp()
          AND NOT EXISTS (SELECT FROM fulfillment.vehicle_safety_holds h
              WHERE h.captain_person_id = c.person_id AND h.released_at IS NULL)
        ORDER BY c.available_until DESC, c.person_id
    LOOP
        selected_type := candidate.vehicle_type;
        IF gate_active THEN
            SELECT * INTO eligible FROM fulfillment.eligible_store_vehicle(candidate.person_id);
            IF NOT FOUND THEN CONTINUE; END IF;
            selected_type := eligible.vehicle_type;
        END IF;
        items := items || jsonb_build_array(jsonb_build_object(
            'captainPersonId', candidate.person_id, 'vehicleType', selected_type, 'availableUntil', candidate.available_until
        ));
    END LOOP;
    RETURN items;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_vehicle_identity_authorities(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 actor:=fulfillment.vehicle_registry_reviewer(subject);
 IF actor IS NULL THEN RAISE EXCEPTION 'vehicle registry review permission required' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('namespace',namespace,'label',label) ORDER BY namespace),'[]'::jsonb)
 INTO result FROM fulfillment.vehicle_identity_authorities WHERE active;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.list_vehicle_registry_reviews(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 IF before_id IS NOT NULL AND before_id NOT BETWEEN 1 AND 9007199254740991 THEN
    RAISE EXCEPTION 'invalid cursor' USING ERRCODE='22023';
 END IF;
 actor:=fulfillment.vehicle_registry_reviewer(subject);
 IF actor IS NULL THEN RAISE EXCEPTION 'vehicle registry review permission required' USING ERRCODE='42501'; END IF;
 PERFORM pg_advisory_xact_lock_shared(81312,1);
 WITH page AS MATERIALIZED (
    SELECT v AS vehicle,v.id FROM fulfillment.registered_vehicles v
    WHERE before_id IS NULL OR v.id<before_id ORDER BY v.id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((
    SELECT jsonb_agg(fulfillment.registered_vehicle_json(p.vehicle,true) ORDER BY p.id DESC)
    FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p
 ),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.offer_to_bthwani_captain(subject uuid, target_store bigint, target_order bigint, expected bigint, selected_captain bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    owner_person bigint;
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    next_revision bigint;
    gate_active boolean;
    eligible record;
    t_vid bigint := NULL;
    t_srev bigint := NULL;
    t_irev bigint := NULL;
    offer_window constant interval := interval '5 minutes';
BEGIN
    IF expected IS NULL OR expected < 1 OR selected_captain IS NULL OR selected_captain < 1 THEN
        RETURN -1;
    END IF;
    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    SELECT person_id INTO actor FROM identity.identity_links
    WHERE provider_subject = subject FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- Event actor foreign keys need a Person key-share lock. Take it
    -- before the order, as checkout already locks the Person first.
    PERFORM 1 FROM identity.people WHERE id = actor FOR KEY SHARE;

    SELECT * INTO ord FROM commerce.orders WHERE id = target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT m.person_id INTO owner_person FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = ord.store_id AND m.state = 'active' FOR SHARE OF so, m;
    IF target_store IS DISTINCT FROM ord.store_id OR actor IS DISTINCT FROM owner_person THEN
        RETURN 0;
    END IF;
    PERFORM 1 FROM identity.store_access_grants
    WHERE store_id = target_store AND person_id = actor AND revoked_at IS NULL FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF ord.revision <> expected THEN
        IF ord.revision - 1 = expected AND EXISTS (
            SELECT 1 FROM fulfillment.events e
            WHERE e.order_id = target_order AND e.revision = ord.revision
              AND e.actor_id = actor AND e.action = 'target_offer'
              AND EXISTS (
                  SELECT 1 FROM fulfillment.deliveries d
                  WHERE d.order_id = target_order AND d.stage = 'offered'
                    AND d.target_captain_id = selected_captain
              )
        ) THEN RETURN ord.revision; END IF;
        RETURN -1;
    END IF;

    IF ord.status <> 'ready' OR ord.handover_method IS DISTINCT FROM 'delivery'
       OR ord.delivery_source IS DISTINCT FROM 'bthwani' THEN
        RETURN -1;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
       AND NOT finance.platform_cash_selected(target_order) THEN
        RETURN -1;
    END IF;

    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id = target_order;
    IF NOT (task.order_id IS NULL OR task.stage = 'withdrawn' OR
            (task.stage = 'offered' AND task.captain_id IS NULL AND task.reservation_id IS NULL)) THEN
        RETURN -1;
    END IF;

    IF selected_captain IN (ord.customer_person_id, owner_person) THEN
        RETURN -1;
    END IF;
    PERFORM 1 FROM fulfillment.captains c
    WHERE c.person_id = selected_captain AND c.active AND c.available_until > clock_timestamp()
    FOR SHARE OF c;
    IF NOT FOUND THEN RETURN -1; END IF;
    PERFORM 1 FROM fulfillment.captain_vehicles cv
    WHERE cv.captain_person_id = selected_captain FOR SHARE;
    IF EXISTS (
        SELECT 1 FROM fulfillment.vehicle_safety_holds h
        WHERE h.captain_person_id = selected_captain AND h.released_at IS NULL
    ) THEN RETURN -1; END IF;

    IF gate_active THEN
        SELECT * INTO eligible FROM fulfillment.eligible_store_vehicle(selected_captain);
        IF NOT FOUND THEN RETURN -1; END IF;
        t_vid := eligible.vehicle_id;
        t_srev := eligible.selection_revision;
        t_irev := eligible.identity_revision;
    END IF;

    INSERT INTO fulfillment.deliveries(
        order_id, stage, target_captain_id, offer_expires_at,
        target_vehicle_id, target_selection_revision, target_identity_revision
    ) VALUES (
        target_order, 'offered', selected_captain, clock_timestamp() + offer_window,
        t_vid, t_srev, t_irev
    ) ON CONFLICT (order_id) DO UPDATE
    SET stage = 'offered',
        captain_id = NULL,
        target_captain_id = excluded.target_captain_id,
        offer_expires_at = excluded.offer_expires_at,
        target_vehicle_id = excluded.target_vehicle_id,
        target_selection_revision = excluded.target_selection_revision,
        target_identity_revision = excluded.target_identity_revision;

    next_revision := commerce.advance_delivery(target_order, false);
    INSERT INTO fulfillment.events(order_id, revision, actor_id, action)
    VALUES (target_order, next_revision, actor, 'target_offer');
    RETURN next_revision;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_list_vehicle_documents() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(
        fulfillment.vehicle_document_json(d)
        ORDER BY (d.verification_state = 'pending') DESC,
                 (d.expires_on IS NULL) ASC,
                 d.expires_on ASC,
                 d.updated_at DESC,
                 d.captain_person_id ASC,
                 d.doc_type ASC
    ), '[]'::jsonb)
    FROM fulfillment.captain_vehicle_documents d;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_list_vehicles() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(
        fulfillment.vehicle_json(v) || jsonb_build_object('captainActive', c.active)
        ORDER BY (v.verification_state = 'pending') DESC, v.updated_at DESC, v.captain_person_id ASC
    ), '[]'::jsonb)
    FROM fulfillment.captain_vehicles v
    JOIN fulfillment.captains c ON c.person_id = v.captain_person_id;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_review_vehicle(target_captain bigint, expected_revision bigint, next_state text, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    norm_note text := btrim(coalesce(note, ''));
    existing fulfillment.captain_vehicles;
    cap_active boolean;
BEGIN
    IF next_state IS NULL OR next_state NOT IN ('verified', 'rejected') THEN
        RAISE EXCEPTION 'invalid verification state' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]' OR (next_state = 'rejected' AND norm_note = '') THEN
        RAISE EXCEPTION 'invalid review note' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM fulfillment.captain_vehicles WHERE captain_person_id = target_captain FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.captain_vehicles
    SET verification_state = next_state,
        review_note = norm_note,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE captain_person_id = target_captain
    RETURNING * INTO existing;
    SELECT active INTO cap_active FROM fulfillment.captains WHERE person_id = target_captain;
    RETURN fulfillment.vehicle_json(existing) || jsonb_build_object('captainActive', cap_active);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_review_vehicle_document(target_captain bigint, d_type text, expected_revision bigint, next_state text, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    norm_note text := btrim(coalesce(note, ''));
    existing fulfillment.captain_vehicle_documents;
BEGIN
    IF d_type IS NULL OR d_type NOT IN ('driver_license', 'vehicle_registration', 'insurance') THEN
        RAISE EXCEPTION 'invalid document type' USING ERRCODE = '22023';
    END IF;
    IF next_state IS NULL OR next_state NOT IN ('verified', 'rejected') THEN
        RAISE EXCEPTION 'invalid verification state' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]' OR (next_state = 'rejected' AND norm_note = '') THEN
        RAISE EXCEPTION 'invalid review note' USING ERRCODE = '22023';
    END IF;
    PERFORM 1 FROM fulfillment.captain_vehicles WHERE captain_person_id = target_captain FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    SELECT * INTO existing
    FROM fulfillment.captain_vehicle_documents
    WHERE captain_person_id = target_captain AND doc_type = d_type
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF existing.revision IS DISTINCT FROM expected_revision THEN
        RAISE EXCEPTION 'document revision conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.captain_vehicle_documents
    SET verification_state = next_state,
        review_note = norm_note,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE captain_person_id = target_captain AND doc_type = d_type
    RETURNING * INTO existing;
    RETURN fulfillment.vehicle_document_json(existing);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_vehicle_document_contexts() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'document', fulfillment.vehicle_document_json(d),
        'vehicle', jsonb_build_object(
            'vehicleType', v.vehicle_type,
            'plateNumber', v.plate_number,
            'makeModel', v.make_model,
            'revision', v.revision
        )
    ) ORDER BY (d.verification_state = 'pending') DESC,
               (d.expires_on IS NULL) ASC, d.expires_on ASC,
               d.updated_at DESC, d.captain_person_id ASC, d.doc_type ASC), '[]'::jsonb)
    FROM fulfillment.captain_vehicle_documents d
    JOIN fulfillment.captain_vehicles v USING (captain_person_id);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_vehicle_inspections() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(fulfillment.inspection_report_json(r::fulfillment.vehicle_inspection_reports) ORDER BY r.reported_at DESC, r.id DESC), '[]'::jsonb)
    FROM (
        SELECT * FROM fulfillment.vehicle_inspection_reports ORDER BY reported_at DESC, id DESC LIMIT 100
    ) r;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_vehicle_inspections_before(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE anchor timestamptz;
BEGIN
    IF NOT EXISTS (
        SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
        WHERE l.provider_subject=subject AND o.state='active'
    ) THEN RETURN NULL; END IF;
    SELECT reported_at INTO anchor FROM fulfillment.vehicle_inspection_reports WHERE id=before_id;
    IF NOT FOUND THEN RETURN NULL; END IF;
    RETURN coalesce((
        SELECT jsonb_agg(fulfillment.inspection_report_json(r::fulfillment.vehicle_inspection_reports)
                         ORDER BY r.reported_at DESC, r.id DESC)
        FROM (
            SELECT * FROM fulfillment.vehicle_inspection_reports
            WHERE (reported_at,id)<(anchor,before_id)
            ORDER BY reported_at DESC,id DESC LIMIT 100
        ) r
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.operator_vehicle_safety_holds(subject uuid, captain bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF fulfillment.maintenance_operator(subject) IS NULL THEN RETURN NULL; END IF;
    IF captain IS NOT NULL AND captain < 1 THEN
        RAISE EXCEPTION 'invalid captain id' USING ERRCODE = '22023';
    END IF;
    RETURN coalesce((
        SELECT jsonb_agg(fulfillment.vehicle_safety_hold_json(h) ORDER BY (h.released_at IS NULL) DESC, h.id DESC)
        FROM (
            SELECT * FROM fulfillment.vehicle_safety_holds
            WHERE captain IS NULL OR captain_person_id = captain
            ORDER BY (released_at IS NULL) DESC, id DESC
            LIMIT 100
        ) h
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.place_registered_vehicle_hold(subject uuid, request_id uuid, p_vehicle_id bigint, p_identity_revision bigint, p_reason text, p_return_conditions text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    norm_reason text := btrim(coalesce(p_reason, ''));
    norm_cond text := btrim(coalesce(p_return_conditions, ''));
    intent jsonb;
    replay jsonb;
    v fulfillment.registered_vehicles;
    saved fulfillment.registered_vehicle_holds;
    result jsonb;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'safety');
    IF actor IS NULL THEN RAISE EXCEPTION 'safety officer grant required' USING ERRCODE = '42501'; END IF;
    IF p_vehicle_id IS NULL OR p_vehicle_id < 1 OR p_identity_revision IS NULL OR p_identity_revision < 1
       OR char_length(norm_reason) NOT BETWEEN 1 AND 500 OR norm_reason ~ '[[:cntrl:]]'
       OR char_length(norm_cond) NOT BETWEEN 1 AND 500 OR norm_cond ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid registered vehicle hold' USING ERRCODE = '22023';
    END IF;
    intent := jsonb_build_object('vehicleId', p_vehicle_id, 'identityRevision', p_identity_revision, 'reason', norm_reason, 'returnConditions', norm_cond);
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.va_cmd:' || actor::text || ':' || request_id::text, 0));
    replay := fulfillment.vehicle_assignment_replay(actor, request_id, 'place_vehicle_hold', intent);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    PERFORM pg_advisory_xact_lock(81312, 1);
    SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = p_vehicle_id;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF v.identity_revision <> p_identity_revision THEN
        RAISE EXCEPTION 'vehicle identity revision conflict' USING ERRCODE = '40001';
    END IF;
    IF EXISTS (SELECT 1 FROM fulfillment.registered_vehicle_holds h WHERE h.vehicle_id = p_vehicle_id AND h.released_at IS NULL) THEN
        RAISE EXCEPTION 'active vehicle hold already exists' USING ERRCODE = '40001';
    END IF;
    INSERT INTO fulfillment.registered_vehicle_holds(
        vehicle_id, identity_revision, reason, return_conditions, placed_by
    ) VALUES (
        p_vehicle_id, p_identity_revision, norm_reason, norm_cond, actor
    ) RETURNING * INTO saved;

    result := fulfillment.registered_vehicle_hold_json(saved);
    INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
    VALUES (actor, request_id, 'place_vehicle_hold', intent, result);
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.place_vehicle_safety_hold(subject uuid, request_key uuid, captain bigint, expected_revision bigint, hold_reason text, conditions text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    v fulfillment.captain_vehicles%ROWTYPE;
    h fulfillment.vehicle_safety_holds%ROWTYPE;
    norm_reason text := btrim(coalesce(hold_reason, ''));
    norm_conditions text := btrim(coalesce(conditions, ''));
BEGIN
    actor := fulfillment.maintenance_operator(subject);
    IF actor IS NULL THEN RETURN NULL; END IF;
    IF request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR captain IS NULL OR captain < 1
       OR expected_revision IS NULL OR expected_revision < 1
       OR char_length(norm_reason) NOT BETWEEN 1 AND 500 OR norm_reason ~ '[[:cntrl:]]'
       OR char_length(norm_conditions) NOT BETWEEN 1 AND 500 OR norm_conditions ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid safety hold' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.safety_hold.place:' || request_key::text, 0));
    SELECT * INTO h FROM fulfillment.vehicle_safety_holds WHERE place_request_id = request_key;
    IF FOUND THEN
        IF (h.placed_by_operator_id, h.captain_person_id, h.placed_vehicle_revision, h.reason, h.return_conditions)
           IS DISTINCT FROM (actor, captain, expected_revision, norm_reason, norm_conditions) THEN
            RAISE EXCEPTION 'safety hold request conflict' USING ERRCODE = '40001';
        END IF;
        RETURN fulfillment.vehicle_safety_hold_json(h);
    END IF;
    SELECT * INTO v FROM fulfillment.captain_vehicles WHERE captain_person_id = captain FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF v.revision <> expected_revision THEN
        RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
    END IF;
    IF EXISTS (SELECT 1 FROM fulfillment.vehicle_safety_holds WHERE captain_person_id = captain AND released_at IS NULL) THEN
        RAISE EXCEPTION 'active safety hold exists' USING ERRCODE = '40001';
    END IF;
    INSERT INTO fulfillment.vehicle_safety_holds(
        captain_person_id, place_request_id, placed_by_operator_id, placed_vehicle_revision,
        vehicle_type, plate_number, make_model, reason, return_conditions
    ) VALUES (
        captain, request_key, actor, v.revision,
        v.vehicle_type, v.plate_number, v.make_model, norm_reason, norm_conditions
    ) RETURNING * INTO h;
    RETURN fulfillment.vehicle_safety_hold_json(h);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.publish_vehicle_service_policy(subject uuid, request_id uuid, service_name text, expected_version bigint, rules jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    head fulfillment.vehicle_service_policy_heads;
    intent jsonb;
    replay jsonb;
    next_version bigint;
    result jsonb;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'policy');
    IF actor IS NULL THEN RAISE EXCEPTION 'policy publisher grant required' USING ERRCODE = '42501'; END IF;
    PERFORM fulfillment.validate_vehicle_service_policy(service_name, rules);
    IF expected_version IS NULL OR expected_version < 0 THEN
        RAISE EXCEPTION 'invalid expected version' USING ERRCODE = '22023';
    END IF;
    intent := jsonb_build_object('service', service_name, 'version', expected_version, 'policy', rules);
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.va_cmd:' || actor::text || ':' || request_id::text, 0));
    replay := fulfillment.vehicle_assignment_replay(actor, request_id, 'publish_service_policy', intent);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    SELECT * INTO head FROM fulfillment.vehicle_service_policy_heads
    WHERE service = service_name FOR UPDATE;
    IF head.version <> expected_version THEN
        RAISE EXCEPTION 'policy version conflict' USING ERRCODE = '40001';
    END IF;
    next_version := head.version + 1;
    INSERT INTO fulfillment.vehicle_service_policies(service, version, policy, published_by)
    VALUES (service_name, next_version, rules, actor);
    UPDATE fulfillment.vehicle_service_policy_heads
    SET version = next_version, updated_at = clock_timestamp()
    WHERE service = service_name;

    result := fulfillment.vehicle_service_policy_json(service_name);
    INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
    VALUES (actor, request_id, 'publish_service_policy', intent, result);
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.read_arrival(subject uuid, target bigint, actor text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; a fulfillment.delivery_arrivals;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
 IF person IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT ar.* INTO a FROM fulfillment.delivery_arrivals ar
 JOIN commerce.orders o ON o.id=ar.order_id JOIN fulfillment.deliveries d ON d.order_id=o.id
 WHERE ar.order_id=target AND o.status='ready' AND d.stage='picked_up' AND
  ((actor='customer' AND o.customer_person_id=person) OR
   (actor='captain' AND d.captain_id=person AND EXISTS(SELECT FROM fulfillment.captains c WHERE c.person_id=person AND c.active)) OR
   (actor='operator' AND EXISTS(SELECT FROM operators.operators op WHERE op.person_id=person AND op.state='active')));
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 RETURN fulfillment.arrival_json(a,actor);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.read_live_location(subject uuid, target bigint) RETURNS TABLE(latitude double precision, longitude double precision, updated_at timestamp with time zone)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT l.latitude,l.longitude,l.updated_at
    FROM fulfillment.live_locations l
    JOIN fulfillment.location_sessions s ON s.order_id=l.order_id AND s.captain_id=l.captain_id
    JOIN fulfillment.captains c ON c.person_id=l.captain_id AND c.active
    JOIN fulfillment.deliveries d ON d.order_id=l.order_id AND d.captain_id=l.captain_id
    JOIN commerce.orders o ON o.id=d.order_id AND o.status='ready'
    JOIN identity.identity_links i ON i.person_id=o.customer_person_id AND i.provider_subject=subject
    WHERE l.order_id=target AND d.stage IN ('authorized','picked_up')
      AND (c.location_revoked_at IS NULL OR s.started_at>c.location_revoked_at)
      AND s.started_at>statement_timestamp()-interval '12 hours'
      AND l.updated_at>statement_timestamp()-interval '90 seconds';
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.reconcile_legacy_vehicle_hold(subject uuid, request_id uuid, p_hold_id bigint, p_vehicle_id bigint, p_identity_revision bigint, p_note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    norm_note text := btrim(coalesce(p_note, ''));
    intent jsonb;
    replay jsonb;
    lh fulfillment.vehicle_safety_holds;
    v fulfillment.registered_vehicles;
    saved fulfillment.legacy_vehicle_hold_bindings;
    result jsonb;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'safety');
    IF actor IS NULL THEN RAISE EXCEPTION 'safety officer grant required' USING ERRCODE = '42501'; END IF;
    IF p_hold_id IS NULL OR p_hold_id < 1 OR p_vehicle_id IS NULL OR p_vehicle_id < 1
       OR p_identity_revision IS NULL OR p_identity_revision < 1
       OR char_length(norm_note) NOT BETWEEN 1 AND 500 OR norm_note ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid legacy hold reconciliation' USING ERRCODE = '22023';
    END IF;
    intent := jsonb_build_object('holdId', p_hold_id, 'vehicleId', p_vehicle_id, 'identityRevision', p_identity_revision, 'note', norm_note);
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.va_cmd:' || actor::text || ':' || request_id::text, 0));
    replay := fulfillment.vehicle_assignment_replay(actor, request_id, 'reconcile_legacy_hold', intent);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    PERFORM pg_advisory_xact_lock(81312, 1);
    SELECT * INTO lh FROM fulfillment.vehicle_safety_holds WHERE id = p_hold_id;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = p_vehicle_id;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF v.identity_revision <> p_identity_revision THEN
        RAISE EXCEPTION 'vehicle identity revision conflict' USING ERRCODE = '40001';
    END IF;
    IF EXISTS (SELECT 1 FROM fulfillment.legacy_vehicle_hold_bindings b WHERE b.legacy_hold_id = p_hold_id) THEN
        RAISE EXCEPTION 'legacy hold already reconciled' USING ERRCODE = '40001';
    END IF;
    INSERT INTO fulfillment.legacy_vehicle_hold_bindings(
        legacy_hold_id, vehicle_id, identity_revision, note, reconciled_by
    ) VALUES (
        p_hold_id, p_vehicle_id, p_identity_revision, norm_note, actor
    ) RETURNING * INTO saved;

    result := fulfillment.legacy_vehicle_hold_binding_json(saved);
    INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
    VALUES (actor, request_id, 'reconcile_legacy_hold', intent, result);
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.record_arrival(subject uuid, target bigint, challenge uuid, lat double precision, lon double precision) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; dest_lat double precision; dest_lon double precision;
 distance double precision; moment timestamptz; a fulfillment.delivery_arrivals;
BEGIN
 IF lat IS NULL OR lon IS NULL OR NOT (lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180) THEN RETURN '400'::jsonb; END IF;
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF person IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT o.delivery_latitude,o.delivery_longitude INTO dest_lat,dest_lon FROM commerce.orders o
  WHERE o.id=target AND o.status='ready' FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM fulfillment.deliveries d WHERE d.order_id=target AND d.captain_id=person AND d.stage='picked_up')
 THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM fulfillment.captains WHERE person_id=person AND active FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO a FROM fulfillment.delivery_arrivals WHERE order_id=target;
 IF FOUND THEN RETURN fulfillment.arrival_json(a,'captain'); END IF;
 IF dest_lat IS NULL OR dest_lon IS NULL THEN RETURN '409'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM fulfillment.arrival_challenges c WHERE c.order_id=target AND c.captain_id=person
  AND c.challenge_id=challenge AND c.expires_at>clock_timestamp()) THEN RETURN '409'::jsonb; END IF;
 -- Haversine distance in metres. Coordinates are used transiently.
 distance:=6371000*2*asin(sqrt(least(1.0,greatest(0.0,
   power(sin(radians(dest_lat-lat)/2),2)+cos(radians(lat))*cos(radians(dest_lat))*
   power(sin(radians(dest_lon-lon)/2),2)))));
 IF distance>150 THEN RETURN '409'::jsonb; END IF;
 moment:=clock_timestamp();
 INSERT INTO fulfillment.delivery_arrivals(order_id,captain_id,arrived_at,alert_mode,reminder_mode)
 VALUES(target,person,moment,notifications.delivery_arrival_mode(target,moment),
  notifications.delivery_arrival_mode(target,moment+interval '2 minutes')) RETURNING * INTO a;
 DELETE FROM fulfillment.arrival_challenges WHERE order_id=target;
 RETURN fulfillment.arrival_json(a,'captain');
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.record_shopping_proof_command(actor bigint, key uuid, args jsonb, result jsonb, digest text) RETURNS jsonb
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 INSERT INTO fulfillment.shopping_group_commands VALUES(actor,key,'confirm_delivery',args,result);
 INSERT INTO fulfillment.shopping_group_proof_commands VALUES(actor,key,digest);
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.record_vehicle_fuel(subject uuid, request_key uuid, captain bigint, expected_revision bigint, fuel text, volume bigint, odometer bigint, filled date, source text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; v fulfillment.captain_vehicles%ROWTYPE; r fulfillment.vehicle_fuel_reports%ROWTYPE;
 ref text:=btrim(coalesce(source,''));
BEGIN
 actor:=fulfillment.maintenance_operator(subject);
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR captain IS NULL OR captain<1 OR
 expected_revision IS NULL OR expected_revision<1 OR fuel IS NULL OR fuel NOT IN ('petrol','diesel','other') OR
 volume IS NULL OR volume NOT BETWEEN 1 AND 1000000000 OR odometer IS NULL OR odometer NOT BETWEEN 0 AND 10000000 OR
 filled IS NULL OR filled<DATE '1900-01-01' OR filled>timezone('Asia/Aden',clock_timestamp())::date OR
 char_length(ref) NOT BETWEEN 1 AND 120 OR ref ~ '[[:cntrl:]]'
 THEN RAISE EXCEPTION 'invalid fuel report' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.fuel:'||request_key::text,0));
 SELECT * INTO r FROM fulfillment.vehicle_fuel_reports WHERE request_id=request_key;
 IF FOUND THEN
  IF (r.operator_person_id,r.captain_person_id,r.vehicle_revision,r.fuel_type,r.volume_ml,r.odometer_km,r.fueled_on,r.reference)
   IS DISTINCT FROM (actor,captain,expected_revision,fuel,volume,odometer,filled,ref)
  THEN RAISE EXCEPTION 'fuel request conflict' USING ERRCODE='40001'; END IF;
  RETURN fulfillment.fuel_report_json(r);
 END IF;
 SELECT * INTO v FROM fulfillment.captain_vehicles WHERE captain_person_id=captain FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF v.revision<>expected_revision THEN RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE='40001'; END IF;
 INSERT INTO fulfillment.vehicle_fuel_reports(request_id,operator_person_id,captain_person_id,vehicle_revision,
 vehicle_type,plate_number,make_model,fuel_type,volume_ml,odometer_km,fueled_on,reference)
 VALUES(request_key,actor,captain,v.revision,v.vehicle_type,v.plate_number,v.make_model,fuel,volume,odometer,filled,ref)
 RETURNING * INTO r;
 RETURN fulfillment.fuel_report_json(r);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.register_vehicle(subject uuid, request_id uuid, vehicle_type text, plate text, model text, color text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; intent jsonb; result jsonb; v fulfillment.registered_vehicles;
BEGIN
 actor:=fulfillment.vehicle_registry_captain(subject,true);
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF NOT fulfillment.vehicle_registry_fields_valid(vehicle_type,plate,model,color) THEN
    RAISE EXCEPTION 'invalid vehicle fields' USING ERRCODE='22023';
 END IF;
 intent:=jsonb_build_array('register',vehicle_type,plate,model,color);
 PERFORM pg_advisory_xact_lock(81312,1);
 result:=fulfillment.vehicle_registry_replay(actor,request_id,intent);
 IF result IS NOT NULL THEN RETURN result; END IF;
 INSERT INTO fulfillment.registered_vehicles(captain_person_id,vehicle_type,plate_number,make_model,color)
 VALUES(actor,vehicle_type,plate,model,color) RETURNING * INTO v;
 result:=fulfillment.registered_vehicle_json(v,false);
 INSERT INTO fulfillment.vehicle_registry_commands(actor_id,request_id,command,result) VALUES(actor,request_id,intent,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd

CREATE TABLE fulfillment.registered_vehicle_holds (
    id bigint NOT NULL,
    vehicle_id bigint NOT NULL,
    identity_revision bigint NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    reason text NOT NULL,
    return_conditions text NOT NULL,
    placed_by bigint NOT NULL,
    placed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    release_note text,
    released_by bigint,
    released_at timestamp with time zone,
    CONSTRAINT registered_vehicle_holds_check CHECK ((((released_at IS NULL) = (release_note IS NULL)) AND ((released_at IS NULL) = (released_by IS NULL)))),
    CONSTRAINT registered_vehicle_holds_identity_revision_check CHECK ((identity_revision > 0)),
    CONSTRAINT registered_vehicle_holds_reason_check CHECK (((char_length(reason) >= 1) AND (char_length(reason) <= 500) AND (reason = btrim(reason)) AND (reason !~ '[[:cntrl:]]'::text))),
    CONSTRAINT registered_vehicle_holds_release_note_check CHECK (((release_note IS NULL) OR ((char_length(release_note) >= 1) AND (char_length(release_note) <= 500) AND (release_note = btrim(release_note)) AND (release_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT registered_vehicle_holds_return_conditions_check CHECK (((char_length(return_conditions) >= 1) AND (char_length(return_conditions) <= 500) AND (return_conditions = btrim(return_conditions)) AND (return_conditions !~ '[[:cntrl:]]'::text))),
    CONSTRAINT registered_vehicle_holds_revision_check CHECK ((revision > 0))
);

-- +goose StatementBegin
CREATE FUNCTION fulfillment.registered_vehicle_hold_json(h fulfillment.registered_vehicle_holds) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', h.id,
        'vehicleId', h.vehicle_id,
        'identityRevision', h.identity_revision,
        'revision', h.revision,
        'active', h.released_at IS NULL,
        'reason', h.reason,
        'returnConditions', h.return_conditions,
        'placedAt', h.placed_at,
        'releaseNote', h.release_note,
        'releasedAt', h.released_at
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.registered_vehicle_json(v fulfillment.registered_vehicles, operator_view boolean) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object(
    'id',v.id,'captainPersonId',v.captain_person_id,'revision',v.revision,'identityRevision',v.identity_revision,
    'vehicleType',v.vehicle_type,'plateNumber',v.plate_number,'makeModel',v.make_model,'color',v.color,
    'verificationState',v.verification_state,'reviewNote',v.review_note,
    'canonicalVehicleId',CASE WHEN operator_view THEN v.canonical_vehicle_id ELSE NULL END,
    'createdAt',v.created_at,'updatedAt',v.updated_at
 );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.release_registered_vehicle_hold(subject uuid, request_id uuid, p_hold_id bigint, p_expected_revision bigint, p_note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    norm_note text := btrim(coalesce(p_note, ''));
    intent jsonb;
    replay jsonb;
    h fulfillment.registered_vehicle_holds;
    saved fulfillment.registered_vehicle_holds;
    result jsonb;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'safety');
    IF actor IS NULL THEN RAISE EXCEPTION 'safety officer grant required' USING ERRCODE = '42501'; END IF;
    IF p_hold_id IS NULL OR p_hold_id < 1 OR p_expected_revision IS NULL OR p_expected_revision < 1
       OR char_length(norm_note) NOT BETWEEN 1 AND 500 OR norm_note ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid hold release' USING ERRCODE = '22023';
    END IF;
    intent := jsonb_build_object('holdId', p_hold_id, 'revision', p_expected_revision, 'note', norm_note);
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.va_cmd:' || actor::text || ':' || request_id::text, 0));
    replay := fulfillment.vehicle_assignment_replay(actor, request_id, 'release_vehicle_hold', intent);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    PERFORM pg_advisory_xact_lock(81312, 1);
    SELECT * INTO h FROM fulfillment.registered_vehicle_holds WHERE id = p_hold_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF h.revision <> p_expected_revision THEN
        RAISE EXCEPTION 'hold revision conflict' USING ERRCODE = '40001';
    END IF;
    IF h.released_at IS NOT NULL THEN
        RAISE EXCEPTION 'hold already released' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.registered_vehicle_holds
    SET revision = revision + 1,
        release_note = norm_note,
        released_by = actor,
        released_at = clock_timestamp()
    WHERE id = p_hold_id
    RETURNING * INTO saved;

    result := fulfillment.registered_vehicle_hold_json(saved);
    INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
    VALUES (actor, request_id, 'release_vehicle_hold', intent, result);
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.release_vehicle_safety_hold(subject uuid, request_key uuid, hold_id bigint, expected_revision bigint, note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    v fulfillment.captain_vehicles%ROWTYPE;
    h fulfillment.vehicle_safety_holds%ROWTYPE;
    norm_note text := btrim(coalesce(note, ''));
BEGIN
    actor := fulfillment.maintenance_operator(subject);
    IF actor IS NULL THEN RETURN NULL; END IF;
    IF request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR hold_id IS NULL OR hold_id < 1
       OR expected_revision IS NULL OR expected_revision < 1
       OR char_length(norm_note) NOT BETWEEN 1 AND 500 OR norm_note ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid safety hold release' USING ERRCODE = '22023';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.safety_hold.release:' || request_key::text, 0));
    SELECT * INTO h FROM fulfillment.vehicle_safety_holds WHERE release_request_id = request_key;
    IF FOUND THEN
        IF (h.id, h.released_by_operator_id, h.released_vehicle_revision, h.release_note)
           IS DISTINCT FROM (hold_id, actor, expected_revision, norm_note) THEN
            RAISE EXCEPTION 'safety hold release conflict' USING ERRCODE = '40001';
        END IF;
        RETURN fulfillment.vehicle_safety_hold_json(h);
    END IF;
    SELECT * INTO h FROM fulfillment.vehicle_safety_holds WHERE id = hold_id;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO v FROM fulfillment.captain_vehicles WHERE captain_person_id = h.captain_person_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF v.revision <> expected_revision THEN
        RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
    END IF;
    SELECT * INTO h FROM fulfillment.vehicle_safety_holds WHERE id = hold_id FOR UPDATE;
    IF h.released_at IS NOT NULL THEN
        RAISE EXCEPTION 'safety hold already released' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.vehicle_safety_holds
    SET release_request_id = request_key,
        released_by_operator_id = actor,
        released_vehicle_revision = v.revision,
        release_note = norm_note,
        released_at = clock_timestamp()
    WHERE id = hold_id
    RETURNING * INTO h;
    RETURN fulfillment.vehicle_safety_hold_json(h);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.reoffer_automatic(subject uuid, target_store bigint, target_order bigint, expected bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    owner_person bigint;
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    next_revision bigint;
    gate_active boolean;
    offer_window constant interval := interval '5 minutes';
BEGIN
    IF expected IS NULL OR expected < 1 THEN RETURN -1; END IF;
    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    SELECT person_id INTO actor FROM identity.identity_links
    WHERE provider_subject = subject FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- Event actor foreign keys need a Person key-share lock. Take it
    -- before the order, as checkout already locks the Person first.
    PERFORM 1 FROM identity.people WHERE id = actor FOR KEY SHARE;

    SELECT * INTO ord FROM commerce.orders WHERE id = target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT m.person_id INTO owner_person FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = ord.store_id AND m.state = 'active' FOR SHARE OF so, m;
    IF target_store IS DISTINCT FROM ord.store_id OR actor IS DISTINCT FROM owner_person THEN
        RETURN 0;
    END IF;
    PERFORM 1 FROM identity.store_access_grants
    WHERE store_id = target_store AND person_id = actor AND revoked_at IS NULL FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF ord.revision <> expected THEN
        IF ord.revision - 1 = expected AND EXISTS (
            SELECT 1 FROM fulfillment.events e
            WHERE e.order_id = target_order AND e.revision = ord.revision
              AND e.actor_id = actor AND e.action = 'reoffer_auto'
        ) THEN RETURN ord.revision; END IF;
        RETURN -1;
    END IF;

    IF ord.status <> 'ready' OR ord.handover_method IS DISTINCT FROM 'delivery'
       OR ord.delivery_source IS DISTINCT FROM 'bthwani' THEN
        RETURN -1;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
       AND NOT finance.platform_cash_selected(target_order) THEN
        RETURN -1;
    END IF;

    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id = target_order;
    IF task.stage = 'offered' AND task.target_captain_id IS NULL
       AND task.offer_expires_at > clock_timestamp() THEN RETURN ord.revision; END IF;
    IF task.order_id IS NULL OR NOT (task.stage = 'withdrawn' OR
            (task.stage = 'offered' AND task.captain_id IS NULL AND task.reservation_id IS NULL)) THEN
        RETURN -1;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM fulfillment.captains c
           WHERE c.active AND c.person_id NOT IN (ord.customer_person_id, owner_person)
             AND c.available_until > clock_timestamp()
             AND NOT EXISTS (
                 SELECT 1 FROM fulfillment.vehicle_safety_holds h
                 WHERE h.captain_person_id = c.person_id AND h.released_at IS NULL
             )
             AND (NOT gate_active OR EXISTS (SELECT FROM fulfillment.eligible_store_vehicle(c.person_id))))
    THEN RETURN -1; END IF;

    UPDATE fulfillment.deliveries
    SET stage = 'offered',
        captain_id = NULL,
        target_captain_id = NULL, target_vehicle_id = NULL,
        target_selection_revision = NULL, target_identity_revision = NULL,
        offer_expires_at = clock_timestamp() + offer_window
    WHERE order_id = target_order;

    next_revision := commerce.advance_delivery(target_order, false);
    INSERT INTO fulfillment.events(order_id, revision, actor_id, action)
    VALUES (target_order, next_revision, actor, 'reoffer_auto');
    RETURN next_revision;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.reserve_vehicle_assignment(task_kind text, p_task_id bigint, p_claim_revision bigint, p_captain bigint, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint, p_ride_class text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    existing fulfillment.vehicle_assignment_reservations;
    sel fulfillment.vehicle_registry_selections;
    v fulfillment.registered_vehicles;
    pol_ver bigint;
    created fulfillment.vehicle_assignment_reservations;
BEGIN
    IF task_kind NOT IN ('store', 'ride', 'parcel', 'shopping') OR p_task_id IS NULL OR p_task_id < 1
       OR p_claim_revision IS NULL OR p_claim_revision < 1 OR p_captain IS NULL OR p_captain < 1
       OR p_vehicle_id IS NULL OR p_vehicle_id < 1 OR p_selection_revision IS NULL OR p_selection_revision < 1
       OR p_identity_revision IS NULL OR p_identity_revision < 1 THEN
        RAISE EXCEPTION 'invalid vehicle assignment binding' USING ERRCODE = '22023';
    END IF;

    -- Idempotent replay for identical task/claim revision/binding.
    SELECT * INTO existing FROM fulfillment.vehicle_assignment_reservations
    WHERE kind = task_kind AND task_id = p_task_id AND claim_revision = p_claim_revision;
    IF FOUND THEN
        IF (existing.captain_person_id, existing.vehicle_id, existing.selection_revision, existing.identity_revision)
           IS DISTINCT FROM (p_captain, p_vehicle_id, p_selection_revision, p_identity_revision) THEN
            RAISE EXCEPTION 'conflicting reservation binding' USING ERRCODE = '40001';
        END IF;
        RETURN jsonb_build_object(
            'reservationId', existing.id,
            'vehicleId', existing.vehicle_id,
            'selectionRevision', existing.selection_revision,
            'identityRevision', existing.identity_revision,
            'policyVersion', existing.policy_version
        );
    END IF;

    -- Block new assignment if Captain has any unresolved legacy active task from cutover inventory.
    IF EXISTS (
        SELECT 1 FROM fulfillment.legacy_active_task_inventory li
        WHERE li.captain_person_id = p_captain AND li.resolved_at IS NULL
    ) THEN
        RAISE EXCEPTION 'captain has unresolved legacy active task' USING ERRCODE = '40001';
    END IF;

    -- Shared registry lock (legacy vehicle row lock must already be held by caller).
    PERFORM pg_advisory_xact_lock_shared(81312, 1);

    SELECT * INTO sel FROM fulfillment.vehicle_registry_selections
    WHERE captain_person_id = p_captain;
    IF NOT FOUND OR sel.vehicle_id IS DISTINCT FROM p_vehicle_id OR sel.revision IS DISTINCT FROM p_selection_revision THEN
        RAISE EXCEPTION 'vehicle selection changed' USING ERRCODE = '40001';
    END IF;

    SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = p_vehicle_id;
    IF NOT FOUND OR v.captain_person_id <> p_captain OR v.verification_state <> 'verified'
       OR v.identity_revision IS DISTINCT FROM p_identity_revision THEN
        RAISE EXCEPTION 'vehicle not eligible or identity changed' USING ERRCODE = '40001';
    END IF;

    IF EXISTS (
        SELECT 1 FROM fulfillment.registered_vehicle_holds h
        WHERE h.vehicle_id = p_vehicle_id AND h.released_at IS NULL
    ) THEN
        RAISE EXCEPTION 'vehicle is under safety hold' USING ERRCODE = '40001';
    END IF;

    IF EXISTS (
        SELECT 1 FROM fulfillment.vehicle_safety_holds h
        WHERE h.captain_person_id = p_captain AND h.released_at IS NULL
    ) THEN
        RAISE EXCEPTION 'captain has legacy safety hold' USING ERRCODE = '40001';
    END IF;

    pol_ver := fulfillment.check_vehicle_assignment_policy(task_kind, v, p_ride_class);

    INSERT INTO fulfillment.vehicle_assignment_reservations(
        kind, task_id, claim_revision, captain_person_id, vehicle_id,
        selection_revision, identity_revision, policy_version
    ) VALUES (
        task_kind, p_task_id, p_claim_revision, p_captain, p_vehicle_id,
        p_selection_revision, p_identity_revision, pol_ver
    ) RETURNING * INTO created;

    RETURN jsonb_build_object(
        'reservationId', created.id,
        'vehicleId', created.vehicle_id,
        'selectionRevision', created.selection_revision,
        'identityRevision', created.identity_revision,
        'policyVersion', created.policy_version
    );
EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'vehicle assignment already reserved' USING ERRCODE = '40001';
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.resolve_arrival(subject uuid, target bigint, explanation text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; a fulfillment.delivery_arrivals;
BEGIN
 IF explanation IS NULL OR char_length(explanation) NOT BETWEEN 1 AND 1000 OR explanation<>btrim(explanation)
  OR explanation ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT l.person_id INTO person FROM identity.identity_links l JOIN operators.operators op ON op.person_id=l.person_id
 WHERE l.provider_subject=subject AND op.state='active' FOR SHARE OF l,op;
 IF person IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM commerce.orders WHERE id=target AND status='ready' FOR UPDATE;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=target AND stage='picked_up') THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO a FROM fulfillment.delivery_arrivals WHERE order_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF a.resolved_at IS NOT NULL THEN
  IF a.resolved_by<>person OR a.resolution<>explanation THEN RETURN '409'::jsonb; END IF;
  RETURN fulfillment.arrival_json(a,'operator');
 END IF;
 IF a.acknowledged_at IS NOT NULL OR a.contact_case_id IS NULL OR clock_timestamp()<a.arrived_at+interval '5 minutes' THEN RETURN '409'::jsonb; END IF;
 UPDATE fulfillment.delivery_arrivals SET resolved_at=clock_timestamp(),resolved_by=person,resolution=explanation
 WHERE order_id=target RETURNING * INTO a;
 RETURN fulfillment.arrival_json(a,'operator');
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.review_assignment_document(subject uuid, request_id uuid, p_doc_id bigint, p_expected_revision bigint, p_decision text, p_note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    norm_note text := nullif(btrim(coalesce(p_note, '')), '');
    intent jsonb;
    replay jsonb;
    doc fulfillment.assignment_documents;
    saved fulfillment.assignment_documents;
    result jsonb;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'document_reviewer');
    IF actor IS NULL THEN RAISE EXCEPTION 'document reviewer grant required' USING ERRCODE = '42501'; END IF;
    IF p_decision IS NULL OR p_decision NOT IN ('verified', 'rejected') OR p_expected_revision IS NULL OR p_expected_revision < 1
       OR (norm_note IS NOT NULL AND (char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]'))
       OR (p_decision = 'rejected' AND norm_note IS NULL) THEN
        RAISE EXCEPTION 'invalid document review' USING ERRCODE = '22023';
    END IF;
    intent := jsonb_build_object('documentId', p_doc_id, 'revision', p_expected_revision, 'decision', p_decision, 'note', norm_note);
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.va_cmd:' || actor::text || ':' || request_id::text, 0));
    replay := fulfillment.vehicle_assignment_replay(actor, request_id, 'review_document', intent);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    PERFORM pg_advisory_xact_lock(81312, 1);
    SELECT * INTO doc FROM fulfillment.assignment_documents WHERE id = p_doc_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF EXISTS (SELECT FROM fulfillment.assignment_documents newer
        WHERE newer.captain_person_id=doc.captain_person_id AND newer.doc_type=doc.doc_type
          AND newer.vehicle_id IS NOT DISTINCT FROM doc.vehicle_id AND newer.id>doc.id) THEN
        RAISE EXCEPTION 'document superseded' USING ERRCODE='40001';
    END IF;
    IF doc.revision <> p_expected_revision THEN
        RAISE EXCEPTION 'document revision conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.assignment_documents
    SET state = p_decision,
        review_note = norm_note,
        reviewed_by = actor,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = p_doc_id
    RETURNING * INTO saved;

    result := fulfillment.assignment_document_json(saved);
    INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
    VALUES (actor, request_id, 'review_document', intent, result);
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.review_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_revision bigint, decision text, note text, identity_namespace text, identity_reference text, canonical_vehicle_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; intent jsonb; result jsonb; v fulfillment.registered_vehicles; canonical fulfillment.registered_vehicles;
 norm_note text:=nullif(btrim(coalesce(note,'')),'');
BEGIN
 actor:=fulfillment.vehicle_registry_reviewer(subject);
 IF actor IS NULL THEN RAISE EXCEPTION 'vehicle registry review permission required' USING ERRCODE='42501'; END IF;
 IF vehicle_id IS NULL OR vehicle_id NOT BETWEEN 1 AND 9007199254740991 OR expected_revision IS NULL OR expected_revision<1
 OR decision IS NULL OR decision NOT IN ('verified','rejected','duplicate')
 OR char_length(norm_note)>240 OR norm_note ~ '[[:cntrl:]]'
 OR (decision IN ('rejected','duplicate') AND norm_note IS NULL) THEN
    RAISE EXCEPTION 'invalid vehicle review' USING ERRCODE='22023';
 END IF;
 IF decision='rejected' THEN
    IF identity_namespace IS NOT NULL OR identity_reference IS NOT NULL OR canonical_vehicle_id IS NOT NULL THEN
       RAISE EXCEPTION 'unexpected identity evidence' USING ERRCODE='22023';
    END IF;
 ELSE
    IF identity_namespace IS NULL OR identity_namespace !~ '^[a-z][a-z0-9_]{0,79}$'
       OR identity_reference IS NULL OR identity_reference !~ '^[A-Z0-9]{1,160}$'
       OR (decision='verified' AND canonical_vehicle_id IS NOT NULL)
       OR (decision='duplicate' AND (canonical_vehicle_id IS NULL OR canonical_vehicle_id NOT BETWEEN 1 AND 9007199254740991
                                     OR canonical_vehicle_id=vehicle_id)) THEN
       RAISE EXCEPTION 'invalid identity evidence' USING ERRCODE='22023';
    END IF;
 END IF;
 intent:=jsonb_build_array('review',vehicle_id,expected_revision,decision,note,identity_namespace,identity_reference,canonical_vehicle_id);
 PERFORM pg_advisory_xact_lock(81312,1);
 result:=fulfillment.vehicle_registry_replay(actor,request_id,intent);
 IF result IS NOT NULL THEN RETURN result; END IF;
 SELECT * INTO v FROM fulfillment.registered_vehicles r WHERE r.id=vehicle_id FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF v.revision<>expected_revision THEN RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE='40001'; END IF;
 IF decision<>'rejected' THEN
    PERFORM 1 FROM fulfillment.vehicle_identity_authorities a WHERE a.namespace=identity_namespace AND a.active FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'identity authority unavailable' USING ERRCODE='22023'; END IF;
    IF v.identity_reference IS NOT NULL AND
       (v.identity_namespace,v.identity_reference) IS DISTINCT FROM (identity_namespace,identity_reference) THEN
       RAISE EXCEPTION 'permanent vehicle identity conflict' USING ERRCODE='40001';
    END IF;
    IF decision='verified' THEN
       IF EXISTS(SELECT 1 FROM fulfillment.registered_vehicles r WHERE r.identity_namespace=review_registered_vehicle.identity_namespace
          AND r.identity_reference=review_registered_vehicle.identity_reference AND r.id<>vehicle_id) THEN
          RAISE EXCEPTION 'vehicle identity already registered' USING ERRCODE='40001';
       END IF;
    ELSE
       IF v.identity_reference IS NOT NULL THEN
          RAISE EXCEPTION 'permanent vehicle identity conflict' USING ERRCODE='40001';
       END IF;
       SELECT * INTO canonical FROM fulfillment.registered_vehicles r WHERE r.id=review_registered_vehicle.canonical_vehicle_id
         AND r.identity_namespace=review_registered_vehicle.identity_namespace
         AND r.identity_reference=review_registered_vehicle.identity_reference;
       IF NOT FOUND THEN RAISE EXCEPTION 'canonical identity conflict' USING ERRCODE='40001'; END IF;
    END IF;
 END IF;
 UPDATE fulfillment.registered_vehicles r SET
    verification_state=decision,review_note=norm_note,
    identity_namespace=CASE WHEN decision='verified' THEN review_registered_vehicle.identity_namespace ELSE r.identity_namespace END,
    identity_reference=CASE WHEN decision='verified' THEN review_registered_vehicle.identity_reference ELSE r.identity_reference END,
    canonical_vehicle_id=CASE WHEN decision='duplicate' THEN review_registered_vehicle.canonical_vehicle_id ELSE NULL END,
    revision=r.revision+1,updated_at=clock_timestamp()
 WHERE r.id=vehicle_id RETURNING * INTO v;
 IF decision<>'verified' THEN
    UPDATE fulfillment.vehicle_registry_selections s SET vehicle_id=NULL,revision=s.revision+1,updated_at=clock_timestamp()
    WHERE s.vehicle_id=review_registered_vehicle.vehicle_id;
 END IF;
 result:=fulfillment.registered_vehicle_json(v,true);
 INSERT INTO fulfillment.vehicle_registry_commands(actor_id,request_id,command,result) VALUES(actor,request_id,intent,result);
 RETURN result;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.revoke_location_session(target bigint, person bigint, session_key uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF EXISTS(SELECT FROM fulfillment.location_session_revocations WHERE order_id=target AND captain_id=person
      AND session_id='00000000-0000-0000-0000-000000000000') THEN RETURN; END IF;
    -- Callers hold the order lock. At the limit, fence all future starts
    -- for this Captain and delivery while preserving other active sessions.
    IF (SELECT count(*) FROM fulfillment.location_session_revocations
        WHERE order_id=target AND captain_id=person)>=128 THEN
      INSERT INTO fulfillment.location_session_revocations(order_id,captain_id,session_id)
        VALUES(target,person,'00000000-0000-0000-0000-000000000000') ON CONFLICT DO NOTHING;
    ELSE
      INSERT INTO fulfillment.location_session_revocations(order_id,captain_id,session_id)
        VALUES(target,person,session_key) ON CONFLICT DO NOTHING;
    END IF;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.rotate_proof() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    NEW.handoff_code := CASE WHEN NEW.stage = 'picked_up' THEN left(gen_random_uuid()::text,8) END;
    NEW.retry_after := NULL;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.select_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_selection_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; intent jsonb; result jsonb; v fulfillment.registered_vehicles; current_revision bigint;
BEGIN
 actor:=fulfillment.vehicle_registry_captain(subject,true);
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF vehicle_id IS NULL OR vehicle_id NOT BETWEEN 1 AND 9007199254740991
 OR expected_selection_revision IS NULL OR expected_selection_revision NOT BETWEEN 0 AND 9007199254740991 THEN
    RAISE EXCEPTION 'invalid vehicle selection' USING ERRCODE='22023';
 END IF;
 intent:=jsonb_build_array('select',vehicle_id,expected_selection_revision);
 PERFORM pg_advisory_xact_lock(81312,1);
 result:=fulfillment.vehicle_registry_replay(actor,request_id,intent);
 IF result IS NOT NULL THEN RETURN result; END IF;
 SELECT * INTO v FROM fulfillment.registered_vehicles r WHERE r.id=select_registered_vehicle.vehicle_id AND r.captain_person_id=actor;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF v.verification_state<>'verified' THEN RAISE EXCEPTION 'vehicle identity not verified' USING ERRCODE='40001'; END IF;
 SELECT s.revision INTO current_revision FROM fulfillment.vehicle_registry_selections s WHERE s.captain_person_id=actor;
 current_revision:=coalesce(current_revision,0);
 IF current_revision<>expected_selection_revision THEN RAISE EXCEPTION 'selection revision conflict' USING ERRCODE='40001'; END IF;
 INSERT INTO fulfillment.vehicle_registry_selections(captain_person_id,vehicle_id,revision)
 VALUES(actor,vehicle_id,current_revision+1)
 ON CONFLICT(captain_person_id) DO UPDATE SET vehicle_id=EXCLUDED.vehicle_id,revision=EXCLUDED.revision,updated_at=clock_timestamp();
 result:=jsonb_build_object('vehicleId',vehicle_id,'revision',current_revision+1);
 INSERT INTO fulfillment.vehicle_registry_commands(actor_id,request_id,command,result) VALUES(actor,request_id,intent,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.set_availability(subject uuid, expected bigint, duration_minutes integer) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    captain fulfillment.captains%ROWTYPE;
BEGIN
    IF expected IS NULL OR expected < 1 OR duration_minutes IS NULL OR duration_minutes NOT BETWEEN 0 AND 1440 THEN
        RETURN -1;
    END IF;
    SELECT c.* INTO captain FROM fulfillment.captains c
    JOIN identity.identity_links l ON l.person_id = c.person_id
    WHERE c.active AND l.provider_subject = subject FOR UPDATE OF c FOR SHARE OF l;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- A lost response cannot extend a window or undo a later stop.
    IF captain.availability_revision <> expected THEN
        IF captain.availability_revision - 1 = expected AND captain.last_minutes = duration_minutes THEN
            RETURN captain.availability_revision;
        END IF;
        RETURN -1;
    END IF;

    UPDATE fulfillment.captains
    SET availability_revision = expected + 1, last_minutes = duration_minutes,
        available_until = CASE WHEN duration_minutes > 0 THEN clock_timestamp() + make_interval(mins => duration_minutes) END
    WHERE person_id = captain.person_id;
    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.set_store_captain(subject uuid, target_store bigint, target_captain bigint, is_active boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    owner_person bigint;
    cap_active boolean;
BEGIN
    IF is_active IS NULL THEN
        RETURN -3;
    END IF;

    SELECT m.person_id INTO owner_person
    FROM identity.identity_links l
    JOIN merchants.merchants m ON m.person_id = l.person_id AND m.state = 'active'
    JOIN merchants.store_owners so ON so.merchant_id = m.id AND so.store_id = target_store
    JOIN identity.store_access_grants g ON g.store_id = so.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject
    FOR SHARE OF l, m, so, g;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF target_captain = owner_person THEN
        RETURN -1;
    END IF;

    SELECT c.active INTO cap_active
    FROM fulfillment.captains c
    WHERE c.person_id = target_captain
    FOR KEY SHARE;
    IF NOT FOUND THEN RETURN -4; END IF;

    IF is_active AND NOT cap_active THEN
        RETURN -1;
    END IF;

    INSERT INTO fulfillment.memberships (person_id, store_id, active)
    VALUES (target_captain, target_store, is_active)
    ON CONFLICT (person_id, store_id) DO UPDATE
        SET active = EXCLUDED.active;
    RETURN target_captain;
END;
$$;
-- +goose StatementEnd

CREATE TABLE fulfillment.shopping_groups (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    vehicle_id bigint NOT NULL,
    selection_revision bigint NOT NULL,
    identity_revision bigint NOT NULL,
    selected_by bigint NOT NULL,
    state text DEFAULT 'offered'::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    reservation_id bigint,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT shopping_groups_check CHECK (((state = ANY (ARRAY['accepted'::text, 'closed'::text])) = (reservation_id IS NOT NULL))),
    CONSTRAINT shopping_groups_identity_revision_check CHECK ((identity_revision > 0)),
    CONSTRAINT shopping_groups_revision_check CHECK ((revision > 0)),
    CONSTRAINT shopping_groups_selection_revision_check CHECK ((selection_revision > 0)),
    CONSTRAINT shopping_groups_state_check CHECK ((state = ANY (ARRAY['offered'::text, 'accepted'::text, 'closed'::text, 'cancelled'::text, 'declined'::text])))
);

-- +goose StatementBegin
CREATE FUNCTION fulfillment.shopping_group_json(g fulfillment.shopping_groups) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',g.id,'captainPersonId',g.captain_person_id,'vehicleId',g.vehicle_id,
  'selectionRevision',g.selection_revision,'identityRevision',g.identity_revision,'state',g.state,'revision',g.revision,
  'items',coalesce((SELECT jsonb_agg(jsonb_build_object('requestId',i.request_id,'revision',i.revision,
    'requestRevision',r.revision,'state',i.state) ORDER BY i.request_id)
   FROM fulfillment.shopping_group_items i JOIN shopping.requests r ON r.id=i.request_id WHERE i.group_id=g.id),'[]'::jsonb));
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.shopping_group_replay(actor bigint, key uuid, op text, args jsonb) RETURNS jsonb
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE prior fulfillment.shopping_group_commands;
BEGIN
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000'::uuid THEN
  RAISE EXCEPTION 'Invalid command identity' USING ERRCODE='22023'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('shopping.group:'||actor::text||':'||key::text,0));
 SELECT * INTO prior FROM fulfillment.shopping_group_commands WHERE actor_id=actor AND request_id=key;
 IF FOUND THEN
  IF (prior.operation,prior.input) IS DISTINCT FROM (op,args) THEN
   RAISE EXCEPTION 'Shopping command conflict' USING ERRCODE='40001'; END IF;
  RETURN prior.result;
 END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.shopping_vehicle(captain bigint) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT fulfillment.shopping_vehicle_for(captain,NULL);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.shopping_vehicle_for(captain bigint, own_reservation bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM 1 FROM fulfillment.captains WHERE person_id=captain FOR SHARE;
 PERFORM 1 FROM fulfillment.captain_vehicles WHERE captain_person_id=captain FOR SHARE;
 PERFORM pg_advisory_xact_lock_shared(81312,1);
 PERFORM 1 FROM fulfillment.vehicle_service_policy_heads WHERE service='shopping' FOR SHARE;
 RETURN fulfillment.shopping_vehicle_snapshot(captain,own_reservation);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.shopping_vehicle_snapshot(captain bigint, own_reservation bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE c fulfillment.captains; sel fulfillment.vehicle_registry_selections;
 v fulfillment.registered_vehicles; experience bigint; pol bigint;
BEGIN
 SELECT * INTO c FROM fulfillment.captains WHERE person_id=captain;
 IF NOT FOUND OR NOT c.active OR c.available_until IS NULL OR c.available_until<=clock_timestamp() THEN RETURN NULL; END IF;
 SELECT * INTO sel FROM fulfillment.vehicle_registry_selections WHERE captain_person_id=captain;
 IF NOT FOUND OR sel.vehicle_id IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id=sel.vehicle_id;
 IF NOT FOUND OR v.captain_person_id<>captain OR v.verification_state<>'verified' THEN RETURN NULL; END IF;
 IF EXISTS (SELECT FROM fulfillment.registered_vehicle_holds WHERE vehicle_id=v.id AND released_at IS NULL)
 OR EXISTS (SELECT FROM fulfillment.vehicle_safety_holds WHERE captain_person_id=captain AND released_at IS NULL)
 OR EXISTS (SELECT FROM fulfillment.legacy_active_task_inventory WHERE captain_person_id=captain AND resolved_at IS NULL)
 OR EXISTS (SELECT FROM fulfillment.shopping_legacy_custody WHERE person_id=captain AND old_state IN ('grouped_assigned','delivered') AND resolved_at IS NULL)
 OR EXISTS (SELECT FROM fulfillment.vehicle_assignment_reservations WHERE captain_person_id=captain AND released_at IS NULL
  AND id IS DISTINCT FROM own_reservation)
 OR (own_reservation IS NOT NULL AND NOT EXISTS (SELECT FROM fulfillment.vehicle_assignment_reservations
  WHERE id=own_reservation AND captain_person_id=captain AND vehicle_id=v.id AND kind='shopping'
   AND released_at IS NULL AND selection_revision=sel.revision AND identity_revision=v.identity_revision))
 THEN RETURN NULL; END IF;
 SELECT count(*) INTO experience FROM fulfillment.deliveries WHERE captain_id=captain AND stage='delivered';
 IF experience=0 THEN RETURN NULL; END IF;
 BEGIN
  pol:=fulfillment.vehicle_assignment_policy_snapshot('shopping',v);
 EXCEPTION WHEN serialization_failure THEN RETURN NULL; END;
 RETURN jsonb_build_object('captainPersonId',captain,'vehicleId',v.id,'vehicleType',v.vehicle_type,
  'selectionRevision',sel.revision,'identityRevision',v.identity_revision,'completedStoreMissions',experience);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.start_live_location(subject uuid, target bigint, session_key uuid) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; task fulfillment.deliveries%ROWTYPE;
BEGIN
    IF session_key IS NULL OR session_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN 400; END IF;
    SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
    IF person IS NULL THEN RETURN 404; END IF;
    PERFORM 1 FROM commerce.orders WHERE id=target AND status='ready' FOR UPDATE;
    IF NOT FOUND THEN RETURN 404; END IF;
    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id=target;
    IF task.captain_id IS DISTINCT FROM person OR task.stage NOT IN ('authorized','picked_up') THEN RETURN 404; END IF;
    PERFORM 1 FROM fulfillment.captains WHERE person_id=person AND active FOR SHARE;
    IF NOT FOUND THEN RETURN 404; END IF;
    IF EXISTS(SELECT FROM fulfillment.location_session_revocations WHERE order_id=target AND captain_id=person AND session_id=session_key) THEN RETURN 409; END IF;
    IF EXISTS(SELECT FROM fulfillment.location_sessions WHERE order_id=target AND captain_id=person AND session_id=session_key) THEN
      IF EXISTS(SELECT FROM fulfillment.location_sessions s JOIN fulfillment.captains c ON c.person_id=s.captain_id
        WHERE s.order_id=target AND s.session_id=session_key AND c.location_revoked_at IS NOT NULL
          AND s.started_at<=c.location_revoked_at) THEN RETURN 409; END IF;
      RETURN 200;
    END IF;
    -- A displaced session cannot replace its successor through a delayed start.
    IF EXISTS(SELECT FROM fulfillment.location_session_revocations WHERE order_id=target AND captain_id=person
      AND session_id='00000000-0000-0000-0000-000000000000') THEN RETURN 409; END IF;
    IF (SELECT count(*) FROM fulfillment.location_session_revocations WHERE order_id=target AND captain_id=person)>=128 THEN
      RETURN 409;
    END IF;
    PERFORM fulfillment.revoke_location_session(order_id,captain_id,session_id)
      FROM fulfillment.location_sessions WHERE order_id=target AND session_id<>session_key;
    DELETE FROM fulfillment.live_locations WHERE order_id=target;
    INSERT INTO fulfillment.location_sessions(order_id,captain_id,session_id) VALUES(target,person,session_key)
      ON CONFLICT(order_id) DO UPDATE SET captain_id=excluded.captain_id,session_id=excluded.session_id,started_at=clock_timestamp();
    RETURN 200;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.submit_captain_assignment_document(subject uuid, request_id uuid, p_vehicle_id bigint, p_identity_revision bigint, p_doc_type text, p_doc_number text, p_expires_on date, p_expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    norm_num text := btrim(coalesce(p_doc_number, ''));
    intent jsonb;
    replay jsonb;
    v fulfillment.registered_vehicles;
    existing fulfillment.assignment_documents;
    saved fulfillment.assignment_documents;
    result jsonb;
BEGIN
    cap_id := fulfillment.vehicle_registry_captain(subject, true);
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    IF p_doc_type IS NULL OR p_doc_type NOT IN ('driver_license', 'vehicle_registration', 'insurance')
       OR char_length(norm_num) NOT BETWEEN 1 AND 64 OR norm_num ~ '[[:cntrl:]]'
       OR p_expected_revision IS NULL OR p_expected_revision < 0 THEN
        RAISE EXCEPTION 'invalid assignment document' USING ERRCODE = '22023';
    END IF;
    IF p_doc_type = 'driver_license' AND (p_vehicle_id IS NOT NULL OR p_identity_revision IS NOT NULL) THEN
        RAISE EXCEPTION 'driver license must not bind to a vehicle' USING ERRCODE = '22023';
    END IF;
    IF p_doc_type <> 'driver_license' AND (p_vehicle_id IS NULL OR p_identity_revision IS NULL) THEN
        RAISE EXCEPTION 'vehicle document must bind to a vehicle and identity revision' USING ERRCODE = '22023';
    END IF;
    intent := jsonb_build_object(
        'vehicleId', p_vehicle_id, 'identityRevision', p_identity_revision,
        'type', p_doc_type, 'number', norm_num, 'expiresOn', p_expires_on,
        'revision', p_expected_revision
    );
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.va_cmd:' || cap_id::text || ':' || request_id::text, 0));
    replay := fulfillment.vehicle_assignment_replay(cap_id, request_id, 'submit_document', intent);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    PERFORM pg_advisory_xact_lock(81312, 1);
    IF p_vehicle_id IS NOT NULL THEN
        SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = p_vehicle_id;
        IF NOT FOUND OR v.captain_person_id <> cap_id THEN RETURN NULL; END IF;
        IF v.identity_revision <> p_identity_revision THEN
            RAISE EXCEPTION 'vehicle identity revision conflict' USING ERRCODE = '40001';
        END IF;
    END IF;

    SELECT * INTO existing FROM fulfillment.assignment_documents
    WHERE captain_person_id = cap_id
      AND doc_type = p_doc_type
      AND ((p_vehicle_id IS NULL AND vehicle_id IS NULL) OR vehicle_id = p_vehicle_id)
    ORDER BY id DESC LIMIT 1 FOR UPDATE;

    IF NOT FOUND THEN
        IF p_expected_revision <> 0 THEN
            RAISE EXCEPTION 'document revision conflict' USING ERRCODE = '40001';
        END IF;
        INSERT INTO fulfillment.assignment_documents(
            captain_person_id, vehicle_id, identity_revision, doc_type, doc_number, expires_on
        ) VALUES (
            cap_id, p_vehicle_id, p_identity_revision, p_doc_type, norm_num, p_expires_on
        ) RETURNING * INTO saved;
    ELSE
        IF existing.revision <> p_expected_revision THEN
            RAISE EXCEPTION 'document revision conflict' USING ERRCODE = '40001';
        END IF;
        UPDATE fulfillment.assignment_documents
        SET identity_revision = p_identity_revision,
            doc_number = norm_num,
            expires_on = p_expires_on,
            state = 'pending',
            review_note = NULL,
            reviewed_by = NULL,
            revision = revision + 1,
            updated_at = clock_timestamp()
        WHERE id = existing.id
        RETURNING * INTO saved;
    END IF;

    result := fulfillment.assignment_document_json(saved);
    INSERT INTO fulfillment.vehicle_assignment_commands(actor_id, request_id, scope, command, result)
    VALUES (cap_id, request_id, 'submit_document', intent, result);
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.submit_vehicle_inspection(subject uuid, request uuid, expected_vehicle_revision bigint, finding text, observation text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    v fulfillment.captain_vehicles;
    existing fulfillment.vehicle_inspection_reports;
    normalized text := btrim(coalesce(observation, ''));
BEGIN
    IF request IS NULL OR request = '00000000-0000-0000-0000-000000000000'::uuid OR expected_vehicle_revision IS NULL OR expected_vehicle_revision < 1
       OR finding IS NULL OR finding NOT IN ('none', 'reported')
       OR char_length(normalized) > 500 OR normalized ~ '[[:cntrl:]]'
       OR (finding = 'reported' AND normalized = '') THEN
        RAISE EXCEPTION 'invalid inspection' USING ERRCODE = '22023';
    END IF;
    SELECT c.person_id INTO cap_id FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject FOR SHARE OF c;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO v FROM fulfillment.captain_vehicles WHERE captain_person_id = cap_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO existing FROM fulfillment.vehicle_inspection_reports
    WHERE captain_person_id = cap_id AND request_id = request;
    IF FOUND THEN
        IF existing.vehicle_revision IS DISTINCT FROM expected_vehicle_revision
           OR existing.findings IS DISTINCT FROM finding OR existing.notes IS DISTINCT FROM normalized THEN
            RAISE EXCEPTION 'inspection request conflict' USING ERRCODE = '40001';
        END IF;
        RETURN fulfillment.inspection_report_json(existing);
    END IF;
    IF v.revision <> expected_vehicle_revision THEN
        RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
    END IF;
    INSERT INTO fulfillment.vehicle_inspection_reports
        (captain_person_id, request_id, vehicle_revision, vehicle_type, plate_number, make_model, findings, notes)
    VALUES (cap_id, request, v.revision, v.vehicle_type, v.plate_number, v.make_model, finding, normalized)
    RETURNING * INTO existing;
    RETURN fulfillment.inspection_report_json(existing);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.sync_legacy_vehicle_registry() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    v fulfillment.registered_vehicles;
    changed_identity boolean;
BEGIN
    PERFORM pg_advisory_xact_lock(81312,1);
    IF TG_OP='INSERT' THEN
        INSERT INTO fulfillment.registered_vehicles
          (captain_person_id,vehicle_type,plate_number,make_model,color,legacy_captain_id,legacy_revision)
        VALUES (NEW.captain_person_id,NEW.vehicle_type,NEW.plate_number,NEW.make_model,NEW.color,NEW.captain_person_id,NEW.revision);
        RETURN NEW;
    END IF;
    SELECT * INTO v FROM fulfillment.registered_vehicles WHERE legacy_captain_id=NEW.captain_person_id FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'missing legacy vehicle registry' USING ERRCODE='40001'; END IF;
    changed_identity := (v.vehicle_type,v.plate_number,v.make_model)
        IS DISTINCT FROM (NEW.vehicle_type,NEW.plate_number,NEW.make_model);
    IF changed_identity OR v.color IS DISTINCT FROM NEW.color THEN
        UPDATE fulfillment.registered_vehicles SET
          vehicle_type=NEW.vehicle_type,plate_number=NEW.plate_number,make_model=NEW.make_model,color=NEW.color,
          identity_revision=identity_revision+CASE WHEN changed_identity THEN 1 ELSE 0 END,
          verification_state=CASE WHEN changed_identity THEN 'pending' ELSE verification_state END,
          review_note=CASE WHEN changed_identity THEN NULL ELSE review_note END,
          canonical_vehicle_id=CASE WHEN changed_identity THEN NULL ELSE canonical_vehicle_id END,
          revision=revision+1,legacy_revision=NEW.revision,updated_at=clock_timestamp()
        WHERE id=v.id;
        IF changed_identity THEN
            UPDATE fulfillment.vehicle_registry_selections SET vehicle_id=NULL,revision=revision+1,updated_at=clock_timestamp()
            WHERE vehicle_id=v.id;
        END IF;
    ELSE
        UPDATE fulfillment.registered_vehicles SET legacy_revision=NEW.revision WHERE id=v.id;
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.transition(subject uuid, target_order bigint, expected bigint, action text, target_store bigint) RETURNS bigint
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT fulfillment.transition_with_vehicle(subject, target_order, expected, action, target_store, NULL, NULL, NULL);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.transition_with_vehicle(subject uuid, target_order bigint, expected bigint, action text, target_store bigint, p_vehicle_id bigint, p_selection_revision bigint, p_identity_revision bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    actor bigint;
    owner_person bigint;
    next_revision bigint;
    gate_active boolean;
    receipt jsonb;
    res_id bigint;
    offer_window constant interval := interval '5 minutes';
BEGIN
    IF expected IS NULL OR expected < 1 OR action IS NULL THEN RETURN -1; END IF;
    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    SELECT person_id INTO actor FROM identity.identity_links
    WHERE provider_subject = subject FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- Event actor foreign keys need a Person key-share lock. Take it
    -- before the order, as checkout already locks the Person first.
    PERFORM 1 FROM identity.people WHERE id = actor FOR KEY SHARE;

    SELECT * INTO ord FROM commerce.orders WHERE id = target_order FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id = target_order;
    SELECT m.person_id INTO owner_person FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = ord.store_id AND m.state = 'active' FOR SHARE OF so, m;
    IF NOT FOUND AND action NOT IN ('receive', 'pickup') THEN RETURN 0; END IF;

    IF action IN ('authorize', 'reoffer') THEN
        IF target_store IS DISTINCT FROM ord.store_id OR actor IS DISTINCT FROM owner_person THEN RETURN 0; END IF;
        PERFORM 1 FROM identity.store_access_grants WHERE store_id = target_store
            AND person_id = actor AND revoked_at IS NULL FOR SHARE;
        IF NOT FOUND THEN RETURN 0; END IF;
    ELSIF action IN ('request', 'withdraw', 'receive') THEN
        IF actor <> ord.customer_person_id OR target_store IS NOT NULL THEN RETURN 0; END IF;
    ELSIF action IN ('claim', 'pickup', 'decline') THEN
        IF target_store IS NOT NULL OR actor = ord.customer_person_id OR actor = owner_person OR
           (task.captain_id IS DISTINCT FROM actor AND
             NOT (action = 'claim' AND task.stage IS NOT DISTINCT FROM 'offered'
                  AND (task.target_captain_id IS NULL OR task.target_captain_id = actor)) AND
             NOT (action = 'decline' AND task.stage IS NOT DISTINCT FROM 'offered'
                  AND task.target_captain_id IS NOT NULL AND task.target_captain_id = actor) AND
             NOT (action = 'decline' AND ord.revision - 1 = expected AND EXISTS(
                 SELECT FROM fulfillment.events e WHERE e.order_id = target_order AND e.revision = ord.revision
                 AND e.actor_id = actor AND e.action = 'decline'
             ))) THEN RETURN 0; END IF;
        PERFORM 1 FROM fulfillment.captains c
        WHERE c.person_id = actor AND c.active
          AND (ord.delivery_source = 'bthwani' OR EXISTS (
              SELECT FROM fulfillment.memberships ms
              WHERE ms.person_id = c.person_id AND ms.store_id = ord.store_id AND ms.active
              FOR SHARE OF ms))
          AND (task.captain_id = actor OR action = 'decline' OR c.available_until > clock_timestamp())
        FOR SHARE OF c;
        IF NOT FOUND THEN RETURN 0; END IF;
        IF action = 'claim' THEN
            PERFORM 1 FROM fulfillment.captain_vehicles v
            WHERE v.captain_person_id = actor FOR SHARE;
            IF EXISTS (
                SELECT 1 FROM fulfillment.vehicle_safety_holds h
                WHERE h.captain_person_id = actor AND h.released_at IS NULL
            ) THEN RETURN 0; END IF;
        END IF;
    ELSE
        RETURN -1;
    END IF;

    IF ord.revision <> expected THEN
        IF ord.revision - 1 = expected AND EXISTS (
            SELECT FROM fulfillment.events e WHERE e.order_id = target_order AND e.revision = ord.revision
            AND e.actor_id = actor AND e.action = $4
        ) THEN
            IF action = 'claim' AND gate_active AND NOT EXISTS (
                SELECT FROM fulfillment.vehicle_assignment_reservations r
                WHERE r.kind = 'store' AND r.task_id = target_order
                  AND r.claim_revision = ord.revision AND r.captain_person_id = actor
                  AND (r.vehicle_id, r.selection_revision, r.identity_revision)
                      IS NOT DISTINCT FROM (p_vehicle_id, p_selection_revision, p_identity_revision)
            ) THEN RETURN -1; END IF;
            RETURN ord.revision;
        END IF;
        RETURN -1;
    END IF;

    IF ord.status <> 'ready' THEN RETURN -1; END IF;

    IF action = 'request' AND (task.order_id IS NULL OR task.stage = 'withdrawn' OR
       (task.stage = 'offered' AND task.offer_expires_at <= clock_timestamp())) THEN
        IF ord.handover_method IS DISTINCT FROM 'delivery' THEN RETURN -1; END IF;
        IF NOT EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || target_order::text)
           AND NOT finance.platform_cash_selected(target_order) THEN RETURN -1; END IF;
        IF NOT EXISTS (SELECT FROM fulfillment.captains c
               LEFT JOIN fulfillment.memberships ms ON ms.person_id = c.person_id
                   AND ms.store_id = ord.store_id AND ms.active
               WHERE c.active AND c.person_id NOT IN (actor, owner_person)
                 AND c.available_until > clock_timestamp()
                 AND (ord.delivery_source = 'bthwani' OR ms.person_id IS NOT NULL)
                 AND NOT EXISTS (
                     SELECT 1 FROM fulfillment.vehicle_safety_holds h
                     WHERE h.captain_person_id = c.person_id AND h.released_at IS NULL
                 )
                 AND (NOT gate_active OR EXISTS (SELECT FROM fulfillment.eligible_store_vehicle(c.person_id))))
        THEN RETURN -1; END IF;
        INSERT INTO fulfillment.deliveries(order_id, stage, target_captain_id, offer_expires_at,
            target_vehicle_id, target_selection_revision, target_identity_revision)
        VALUES (target_order, 'offered', NULL, clock_timestamp() + offer_window, NULL, NULL, NULL)
        ON CONFLICT (order_id) DO UPDATE
        SET stage = 'offered', target_captain_id = NULL, offer_expires_at = excluded.offer_expires_at,
            target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL;
    ELSIF action = 'withdraw' AND task.stage = 'offered' THEN
        UPDATE fulfillment.deliveries
        SET stage = 'withdrawn', target_captain_id = NULL, offer_expires_at = NULL,
            target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL
        WHERE order_id = target_order;
    ELSIF action = 'claim' AND task.stage = 'offered' THEN
        IF ord.handover_method IS DISTINCT FROM 'delivery' OR task.offer_expires_at <= clock_timestamp() THEN RETURN -1; END IF;
        IF task.target_captain_id IS NOT NULL AND task.target_captain_id <> actor THEN RETURN 0; END IF;
        IF ord.delivery_source = 'bthwani' AND EXISTS (
            SELECT FROM finance.order_commission_terms t
            JOIN finance.store_agreement_versions v ON v.id = t.agreement_version_id
            WHERE t.order_id = target_order AND v.scope = 'synthetic_preview'
        ) AND NOT EXISTS (
            SELECT FROM finance.synthetic_captain_pay_policies p WHERE p.currency = ord.currency
        ) THEN RETURN -2; END IF;
        PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.captain_assignment:' || actor::text, 0));
        IF EXISTS (SELECT FROM fulfillment.deliveries d WHERE d.captain_id = actor
            AND d.stage IN ('assigned', 'authorized', 'picked_up') AND d.order_id <> target_order) THEN
            RETURN -1;
        END IF;
        res_id := NULL;
        IF gate_active THEN
            IF p_vehicle_id IS NULL OR p_selection_revision IS NULL OR p_identity_revision IS NULL THEN
                RAISE EXCEPTION 'vehicle binding required after activation' USING ERRCODE = '40001';
            END IF;
            IF task.target_captain_id IS NOT NULL AND (
                task.target_vehicle_id IS DISTINCT FROM p_vehicle_id
                OR task.target_selection_revision IS DISTINCT FROM p_selection_revision
                OR task.target_identity_revision IS DISTINCT FROM p_identity_revision
            ) THEN
                RAISE EXCEPTION 'targeted offer vehicle binding changed' USING ERRCODE = '40001';
            END IF;
            receipt := fulfillment.reserve_vehicle_assignment(
                'store', target_order, ord.revision + 1, actor,
                p_vehicle_id, p_selection_revision, p_identity_revision, NULL
            );
            res_id := (receipt ->> 'reservationId')::bigint;
        END IF;
        IF finance.platform_cash_selected(target_order) AND
           NOT finance.reserve_platform_cod(target_order, actor, ord.revision + 1) THEN
            IF res_id IS NOT NULL THEN
                RAISE EXCEPTION 'cod reservation failed' USING ERRCODE = '40001';
            END IF;
            RETURN -1;
        END IF;
        UPDATE fulfillment.deliveries
        SET stage = 'assigned', captain_id = actor, target_captain_id = NULL, offer_expires_at = NULL,
            target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL,
            reservation_id = res_id
        WHERE order_id = target_order AND offer_expires_at > clock_timestamp();
        IF NOT FOUND THEN
            PERFORM finance.release_platform_cod(target_order);
            IF res_id IS NOT NULL THEN
                RAISE EXCEPTION 'offer expired' USING ERRCODE = '40001';
            END IF;
            RETURN -1;
        END IF;
    ELSIF action = 'decline' AND (task.stage = 'assigned' OR (task.stage = 'offered' AND task.target_captain_id IS NOT NULL AND task.target_captain_id = actor)) THEN
        PERFORM finance.release_platform_cod(target_order);
        IF task.stage = 'assigned' THEN
            PERFORM fulfillment.finish_vehicle_assignment('store', target_order, task.reservation_id, 'declined');
        END IF;
        UPDATE fulfillment.deliveries
        SET stage = 'withdrawn', captain_id = NULL, target_captain_id = NULL, offer_expires_at = NULL,
            target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL,
            reservation_id = NULL
        WHERE order_id = target_order;
    ELSIF action = 'reoffer' AND task.stage IN ('assigned', 'authorized') THEN
        PERFORM finance.release_platform_cod(target_order);
        PERFORM fulfillment.finish_vehicle_assignment('store', target_order, task.reservation_id, 'reoffered');
        IF ord.handover_method = 'delivery' THEN
            UPDATE fulfillment.deliveries
            SET stage = 'offered', captain_id = NULL, target_captain_id = NULL,
                target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL,
                reservation_id = NULL, offer_expires_at = clock_timestamp() + offer_window
            WHERE order_id = target_order;
        ELSE
            UPDATE fulfillment.deliveries
            SET stage = 'withdrawn', captain_id = NULL, target_captain_id = NULL,
                target_vehicle_id = NULL, target_selection_revision = NULL, target_identity_revision = NULL,
                reservation_id = NULL, offer_expires_at = NULL
            WHERE order_id = target_order;
        END IF;
    ELSIF action = 'authorize' AND task.stage = 'assigned' THEN
        PERFORM 1 FROM fulfillment.captains c
        WHERE c.person_id = task.captain_id AND c.active
          AND (ord.delivery_source = 'bthwani' OR EXISTS (
              SELECT FROM fulfillment.memberships ms
              WHERE ms.person_id = c.person_id AND ms.store_id = ord.store_id AND ms.active
              FOR SHARE OF ms))
        FOR SHARE OF c;
        IF NOT FOUND THEN RETURN -1; END IF;
        PERFORM 1 FROM fulfillment.captain_vehicles v
        WHERE v.captain_person_id = task.captain_id FOR SHARE;
        IF EXISTS (
            SELECT 1 FROM fulfillment.vehicle_safety_holds h
            WHERE h.captain_person_id = task.captain_id AND h.released_at IS NULL
        ) THEN RETURN -1; END IF;
        IF task.reservation_id IS NOT NULL AND EXISTS (
            SELECT 1 FROM fulfillment.vehicle_assignment_reservations vr
            JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = vr.vehicle_id AND h.released_at IS NULL
            WHERE vr.id = task.reservation_id
        ) THEN RETURN -1; END IF;
        UPDATE fulfillment.deliveries SET stage = 'authorized' WHERE order_id = target_order;
    ELSIF action = 'pickup' AND task.stage = 'authorized' THEN
        UPDATE fulfillment.deliveries SET stage = 'picked_up' WHERE order_id = target_order;
    ELSIF action = 'receive' AND task.stage = 'picked_up' THEN
        PERFORM fulfillment.finish_vehicle_assignment('store', target_order, task.reservation_id, 'delivered');
        UPDATE fulfillment.deliveries SET stage = 'delivered' WHERE order_id = target_order;
    ELSE
        RETURN -1;
    END IF;
    next_revision := commerce.advance_delivery(target_order, action = 'receive');
    INSERT INTO fulfillment.events(order_id, revision, actor_id, action)
    VALUES (target_order, next_revision, actor, action);
    RETURN next_revision;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.update_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_revision bigint, vehicle_type text, plate text, model text, color text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; intent jsonb; result jsonb; v fulfillment.registered_vehicles; legacy_id bigint; changed_identity boolean;
BEGIN
 actor:=fulfillment.vehicle_registry_captain(subject,true);
 IF actor IS NULL THEN RETURN NULL; END IF;
 IF vehicle_id IS NULL OR vehicle_id NOT BETWEEN 1 AND 9007199254740991 OR expected_revision IS NULL OR expected_revision<1
 OR NOT fulfillment.vehicle_registry_fields_valid(vehicle_type,plate,model,color) THEN
    RAISE EXCEPTION 'invalid vehicle update' USING ERRCODE='22023';
 END IF;
 intent:=jsonb_build_array('update',vehicle_id,expected_revision,vehicle_type,plate,model,color);
 -- Imported vehicles are synchronized by the legacy trigger. Lock that row
 -- before the registry lock, matching all existing writers.
 SELECT legacy_captain_id INTO legacy_id FROM fulfillment.registered_vehicles
 WHERE id=vehicle_id AND captain_person_id=actor;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF legacy_id IS NOT NULL THEN
    PERFORM 1 FROM fulfillment.captain_vehicles WHERE captain_person_id=legacy_id FOR UPDATE;
 END IF;
 PERFORM pg_advisory_xact_lock(81312,1);
 result:=fulfillment.vehicle_registry_replay(actor,request_id,intent);
 IF result IS NOT NULL THEN RETURN result; END IF;
 SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id=vehicle_id AND captain_person_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF v.revision<>expected_revision THEN RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE='40001'; END IF;
 changed_identity:=(v.vehicle_type,v.plate_number,v.make_model) IS DISTINCT FROM (vehicle_type,plate,model);
 IF legacy_id IS NOT NULL AND (changed_identity OR v.color IS DISTINCT FROM color) THEN
    UPDATE fulfillment.captain_vehicles old SET
      vehicle_type=update_registered_vehicle.vehicle_type,plate_number=plate,make_model=model,color=update_registered_vehicle.color,
      verification_state=CASE WHEN changed_identity THEN 'pending' ELSE old.verification_state END,
      review_note=CASE WHEN changed_identity THEN '' ELSE old.review_note END,
      revision=old.revision+1,updated_at=clock_timestamp()
    WHERE old.captain_person_id=legacy_id;
    SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id=vehicle_id;
 ELSE
    UPDATE fulfillment.registered_vehicles SET
      vehicle_type=update_registered_vehicle.vehicle_type,plate_number=plate,make_model=model,color=update_registered_vehicle.color,
      identity_revision=identity_revision+CASE WHEN changed_identity THEN 1 ELSE 0 END,
      verification_state=CASE WHEN changed_identity THEN 'pending' ELSE verification_state END,
      review_note=CASE WHEN changed_identity THEN NULL ELSE review_note END,
      canonical_vehicle_id=CASE WHEN changed_identity THEN NULL ELSE canonical_vehicle_id END,
      revision=revision+1,updated_at=clock_timestamp()
    WHERE id=vehicle_id RETURNING * INTO v;
    IF changed_identity THEN
       UPDATE fulfillment.vehicle_registry_selections s SET vehicle_id=NULL,revision=s.revision+1,updated_at=clock_timestamp()
       WHERE s.vehicle_id=update_registered_vehicle.vehicle_id;
    END IF;
 END IF;
 result:=fulfillment.registered_vehicle_json(v,false);
 INSERT INTO fulfillment.vehicle_registry_commands(actor_id,request_id,command,result) VALUES(actor,request_id,intent,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.upsert_captain_vehicle(subject uuid, v_type text, v_plate text, v_model text, v_color text, expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    existing fulfillment.captain_vehicles;
    norm_plate text := btrim(coalesce(v_plate, ''));
    norm_model text := btrim(coalesce(v_model, ''));
    norm_color text := btrim(coalesce(v_color, ''));
    row_out fulfillment.captain_vehicles;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    IF v_type IS NULL OR v_type NOT IN ('bicycle', 'motorcycle', 'car', 'van') THEN
        RAISE EXCEPTION 'invalid vehicle type' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_plate) NOT BETWEEN 1 AND 32 OR norm_plate ~ '[[:cntrl:]]'
       OR char_length(norm_model) NOT BETWEEN 1 AND 80 OR norm_model ~ '[[:cntrl:]]'
       OR char_length(norm_color) NOT BETWEEN 1 AND 40 OR norm_color ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid vehicle fields' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM fulfillment.captain_vehicles WHERE captain_person_id = cap_id FOR UPDATE;
    IF NOT FOUND THEN
        IF expected_revision IS NULL OR expected_revision <> 0 THEN
            RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
        END IF;
        INSERT INTO fulfillment.captain_vehicles (captain_person_id, vehicle_type, plate_number, make_model, color)
        VALUES (cap_id, v_type, norm_plate, norm_model, norm_color)
        RETURNING * INTO row_out;
        RETURN fulfillment.vehicle_json(row_out);
    END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'vehicle revision conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.captain_vehicles
    SET vehicle_type = v_type,
        plate_number = norm_plate,
        make_model = norm_model,
        color = norm_color,
        verification_state = 'pending',
        review_note = '',
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE captain_person_id = cap_id
    RETURNING * INTO row_out;
    RETURN fulfillment.vehicle_json(row_out);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.upsert_captain_vehicle_document(subject uuid, d_type text, d_number text, d_expires date, expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    cap_id bigint;
    existing fulfillment.captain_vehicle_documents;
    norm_number text := btrim(coalesce(d_number, ''));
    row_out fulfillment.captain_vehicle_documents;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    PERFORM 1 FROM fulfillment.captain_vehicles WHERE captain_person_id = cap_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'vehicle required before documents' USING ERRCODE = '22023';
    END IF;
    IF d_type IS NULL OR d_type NOT IN ('driver_license', 'vehicle_registration', 'insurance') THEN
        RAISE EXCEPTION 'invalid document type' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_number) NOT BETWEEN 1 AND 64 OR norm_number ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid document number' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing
    FROM fulfillment.captain_vehicle_documents
    WHERE captain_person_id = cap_id AND doc_type = d_type
    FOR UPDATE;
    IF NOT FOUND THEN
        IF expected_revision IS NULL OR expected_revision <> 0 THEN
            RAISE EXCEPTION 'document revision conflict' USING ERRCODE = '40001';
        END IF;
        INSERT INTO fulfillment.captain_vehicle_documents (captain_person_id, doc_type, document_number, expires_on)
        VALUES (cap_id, d_type, norm_number, d_expires)
        RETURNING * INTO row_out;
        RETURN fulfillment.vehicle_document_json(row_out);
    END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'document revision conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE fulfillment.captain_vehicle_documents
    SET document_number = norm_number,
        expires_on = d_expires,
        verification_state = 'pending',
        review_note = '',
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE captain_person_id = cap_id AND doc_type = d_type
    RETURNING * INTO row_out;
    RETURN fulfillment.vehicle_document_json(row_out);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.validate_vehicle_service_policy(service_name text, rules jsonb) RETURNS void
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    v_types jsonb;
    v_docs jsonb;
    v_tz text;
    v_item jsonb;
    v_type text;
    v_expiry text;
    v_seen_docs text[] := ARRAY[]::text[];
    v_rc jsonb;
    v_class text;
    v_class_types jsonb;
BEGIN
    IF service_name IS NULL OR service_name NOT IN ('store', 'ride', 'parcel', 'shopping') THEN
        RAISE EXCEPTION 'invalid service' USING ERRCODE = '22023';
    END IF;
    IF rules IS NULL OR jsonb_typeof(rules) <> 'object' THEN
        RAISE EXCEPTION 'invalid policy object' USING ERRCODE = '22023';
    END IF;
    IF NOT (rules ? 'vehicleTypes' AND rules ? 'documents' AND rules ? 'timeZone') THEN
        RAISE EXCEPTION 'missing required policy fields' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT FROM jsonb_object_keys(rules) k
               WHERE k NOT IN ('vehicleTypes', 'documents', 'timeZone', 'rideClasses')) THEN
        RAISE EXCEPTION 'unexpected policy field' USING ERRCODE = '22023';
    END IF;
    v_types := rules -> 'vehicleTypes';
    v_docs := rules -> 'documents';
    v_tz := rules ->> 'timeZone';
    IF jsonb_typeof(v_types) <> 'array' OR jsonb_array_length(v_types) > 4 THEN
        RAISE EXCEPTION 'invalid vehicleTypes' USING ERRCODE = '22023';
    END IF;
    FOR v_type IN SELECT jsonb_array_elements_text(v_types) LOOP
        IF v_type IS NULL OR v_type NOT IN ('bicycle', 'motorcycle', 'car', 'van') THEN
            RAISE EXCEPTION 'invalid vehicle type in policy' USING ERRCODE = '22023';
        END IF;
    END LOOP;
    IF v_tz IS NULL OR char_length(v_tz) NOT BETWEEN 1 AND 80 OR NOT EXISTS (
        SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = v_tz
    ) THEN
        RAISE EXCEPTION 'invalid timezone in policy' USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(v_docs) <> 'array' OR jsonb_array_length(v_docs) > 3 THEN
        RAISE EXCEPTION 'invalid documents rules' USING ERRCODE = '22023';
    END IF;
    FOR v_item IN SELECT jsonb_array_elements(v_docs) LOOP
        IF jsonb_typeof(v_item) <> 'object' OR NOT (v_item ? 'type' AND v_item ? 'expiry')
           OR EXISTS (SELECT FROM jsonb_object_keys(v_item) k WHERE k NOT IN ('type', 'expiry')) THEN
            RAISE EXCEPTION 'invalid document rule' USING ERRCODE = '22023';
        END IF;
        v_type := v_item ->> 'type';
        v_expiry := v_item ->> 'expiry';
        IF v_type IS NULL OR v_type NOT IN ('driver_license', 'vehicle_registration', 'insurance')
           OR v_expiry IS NULL OR v_expiry NOT IN ('ignore', 'inclusive', 'exclusive')
           OR v_type = ANY(v_seen_docs) THEN
            RAISE EXCEPTION 'invalid or duplicate document rule' USING ERRCODE = '22023';
        END IF;
        v_seen_docs := array_append(v_seen_docs, v_type);
    END LOOP;
    IF rules ? 'rideClasses' AND rules -> 'rideClasses' IS NOT NULL THEN
        IF service_name <> 'ride' OR jsonb_typeof(rules -> 'rideClasses') <> 'object' THEN
            RAISE EXCEPTION 'invalid rideClasses' USING ERRCODE = '22023';
        END IF;
        v_rc := rules -> 'rideClasses';
        FOR v_class IN SELECT jsonb_object_keys(v_rc) LOOP
            IF v_class NOT IN ('economy', 'comfort', 'motorcycle') THEN
                RAISE EXCEPTION 'invalid ride class' USING ERRCODE = '22023';
            END IF;
            v_class_types := v_rc -> v_class;
            IF jsonb_typeof(v_class_types) <> 'array' OR jsonb_array_length(v_class_types) > 4 THEN
                RAISE EXCEPTION 'invalid ride class vehicleTypes' USING ERRCODE = '22023';
            END IF;
            FOR v_type IN SELECT jsonb_array_elements_text(v_class_types) LOOP
                IF v_type IS NULL OR v_type NOT IN ('bicycle', 'motorcycle', 'car', 'van') THEN
                    RAISE EXCEPTION 'invalid ride class vehicle type' USING ERRCODE = '22023';
                END IF;
            END LOOP;
        END LOOP;
    END IF;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_assignment_actor(subject uuid, required_role text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE OF l;
    IF actor IS NULL THEN RETURN NULL; END IF;
    IF required_role = 'safety' THEN
        PERFORM 1 FROM fulfillment.vehicle_safety_officers g WHERE g.person_id = actor AND g.active FOR SHARE;
    ELSIF required_role = 'policy' THEN
        PERFORM 1 FROM fulfillment.vehicle_policy_publishers g WHERE g.person_id = actor AND g.active FOR SHARE;
    ELSIF required_role = 'operator' THEN
        PERFORM 1 FROM fulfillment.vehicle_assignment_operators g WHERE g.person_id = actor AND g.active FOR SHARE;
    ELSIF required_role = 'document_reviewer' THEN
        PERFORM 1 FROM fulfillment.vehicle_assignment_document_reviewers g WHERE g.person_id = actor AND g.active FOR SHARE;
    ELSE
        RETURN NULL;
    END IF;
    IF NOT FOUND THEN RETURN NULL; END IF;
    RETURN actor;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_assignment_policy_snapshot(service_name text, v fulfillment.registered_vehicles, ride_class text DEFAULT NULL::text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    head fulfillment.vehicle_service_policy_heads;
    pol fulfillment.vehicle_service_policies;
    v_rule jsonb;
    v_doc_type text;
    v_expiry text;
    v_today date;
    v_allowed boolean;
    v_doc_ok boolean;
BEGIN
    SELECT * INTO head FROM fulfillment.vehicle_service_policy_heads
    WHERE service = service_name;
    IF NOT FOUND OR head.version = 0 THEN
        RAISE EXCEPTION 'service vehicle policy not published' USING ERRCODE = '40001';
    END IF;
    SELECT * INTO pol FROM fulfillment.vehicle_service_policies
    WHERE service = service_name AND version = head.version;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'service vehicle policy missing' USING ERRCODE = '40001';
    END IF;

    v_allowed := EXISTS (
        SELECT 1 FROM jsonb_array_elements_text(pol.policy -> 'vehicleTypes') t(val)
        WHERE t.val = v.vehicle_type
    );
    IF NOT v_allowed THEN
        RAISE EXCEPTION 'vehicle type not allowed by service policy' USING ERRCODE = '40001';
    END IF;

    IF service_name = 'ride' AND ride_class IS NOT NULL THEN
        IF NOT (pol.policy ? 'rideClasses') OR NOT ((pol.policy -> 'rideClasses') ? ride_class) THEN
            RAISE EXCEPTION 'ride class not configured in service policy' USING ERRCODE = '40001';
        END IF;
        v_allowed := EXISTS (
            SELECT 1 FROM jsonb_array_elements_text((pol.policy -> 'rideClasses') -> ride_class) t(val)
            WHERE t.val = v.vehicle_type
        );
        IF NOT v_allowed THEN
            RAISE EXCEPTION 'vehicle type not allowed for ride class' USING ERRCODE = '40001';
        END IF;
    END IF;

    v_today := (clock_timestamp() AT TIME ZONE (pol.policy ->> 'timeZone'))::date;
    FOR v_rule IN SELECT jsonb_array_elements(pol.policy -> 'documents') LOOP
        v_doc_type := v_rule ->> 'type';
        v_expiry := v_rule ->> 'expiry';
        -- Only the latest logical document can establish eligibility.
        SELECT EXISTS (
            SELECT 1 FROM (
                SELECT d.* FROM fulfillment.assignment_documents d
                WHERE d.captain_person_id = v.captain_person_id AND d.doc_type = v_doc_type
                  AND ((v_doc_type = 'driver_license' AND d.vehicle_id IS NULL)
                    OR (v_doc_type <> 'driver_license' AND d.vehicle_id = v.id))
                ORDER BY d.id DESC LIMIT 1
            ) d
            WHERE d.state = 'verified'
              AND (v_doc_type = 'driver_license' OR d.identity_revision = v.identity_revision)
              AND (
                  v_expiry = 'ignore'
                  OR (v_expiry = 'inclusive' AND d.expires_on IS NOT NULL AND d.expires_on >= v_today)
                  OR (v_expiry = 'exclusive' AND d.expires_on IS NOT NULL AND d.expires_on > v_today)
              )
        ) INTO v_doc_ok;
        IF NOT v_doc_ok THEN
            RAISE EXCEPTION 'required vehicle document missing or expired' USING ERRCODE = '40001';
        END IF;
    END LOOP;
    RETURN pol.version;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_assignment_replay(actor bigint, key uuid, scope_name text, intent jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE rec fulfillment.vehicle_assignment_commands;
BEGIN
    IF key IS NULL OR key = '00000000-0000-0000-0000-000000000000'::uuid THEN
        RAISE EXCEPTION 'invalid request id' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO rec FROM fulfillment.vehicle_assignment_commands
    WHERE actor_id = actor AND request_id = key;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF rec.scope <> scope_name OR rec.command IS DISTINCT FROM intent THEN
        RAISE EXCEPTION 'request id reused with different input' USING ERRCODE = '40001';
    END IF;
    RETURN rec.result;
END;
$$;
-- +goose StatementEnd

CREATE TABLE fulfillment.captain_vehicle_documents (
    captain_person_id bigint NOT NULL,
    doc_type text NOT NULL,
    document_number text NOT NULL,
    expires_on date,
    verification_state text DEFAULT 'pending'::text NOT NULL,
    review_note text DEFAULT ''::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT captain_vehicle_documents_doc_type_check CHECK ((doc_type = ANY (ARRAY['driver_license'::text, 'vehicle_registration'::text, 'insurance'::text]))),
    CONSTRAINT captain_vehicle_documents_document_number_check CHECK (((document_number = btrim(document_number)) AND ((char_length(document_number) >= 1) AND (char_length(document_number) <= 64)) AND (document_number !~ '[[:cntrl:]]'::text))),
    CONSTRAINT captain_vehicle_documents_review_note_check CHECK ((char_length(review_note) <= 240)),
    CONSTRAINT captain_vehicle_documents_revision_check CHECK ((revision >= 1)),
    CONSTRAINT captain_vehicle_documents_verification_state_check CHECK ((verification_state = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text])))
);

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_document_json(d fulfillment.captain_vehicle_documents) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'captainPersonId', d.captain_person_id,
        'docType', d.doc_type,
        'documentNumber', d.document_number,
        'expiresOn', CASE WHEN d.expires_on IS NULL THEN NULL ELSE to_char(d.expires_on, 'YYYY-MM-DD') END,
        'verificationState', d.verification_state,
        'reviewNote', d.review_note,
        'revision', d.revision,
        'updatedAt', d.updated_at
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_fuel_page(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF fulfillment.maintenance_operator(subject) IS NULL THEN RETURN NULL; END IF;
 IF before_id IS NOT NULL AND NOT EXISTS(SELECT FROM fulfillment.vehicle_fuel_reports WHERE id=before_id)
 THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(fulfillment.fuel_report_json(r::fulfillment.vehicle_fuel_reports) ORDER BY r.id DESC)
 FROM (SELECT * FROM fulfillment.vehicle_fuel_reports WHERE before_id IS NULL OR id<before_id ORDER BY id DESC LIMIT 100) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

CREATE TABLE fulfillment.captain_vehicles (
    captain_person_id bigint NOT NULL,
    vehicle_type text NOT NULL,
    plate_number text NOT NULL,
    make_model text NOT NULL,
    color text NOT NULL,
    verification_state text DEFAULT 'pending'::text NOT NULL,
    review_note text DEFAULT ''::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT captain_vehicles_color_check CHECK (((color = btrim(color)) AND ((char_length(color) >= 1) AND (char_length(color) <= 40)) AND (color !~ '[[:cntrl:]]'::text))),
    CONSTRAINT captain_vehicles_make_model_check CHECK (((make_model = btrim(make_model)) AND ((char_length(make_model) >= 1) AND (char_length(make_model) <= 80)) AND (make_model !~ '[[:cntrl:]]'::text))),
    CONSTRAINT captain_vehicles_plate_number_check CHECK (((plate_number = btrim(plate_number)) AND ((char_length(plate_number) >= 1) AND (char_length(plate_number) <= 32)) AND (plate_number !~ '[[:cntrl:]]'::text))),
    CONSTRAINT captain_vehicles_review_note_check CHECK ((char_length(review_note) <= 240)),
    CONSTRAINT captain_vehicles_revision_check CHECK ((revision >= 1)),
    CONSTRAINT captain_vehicles_vehicle_type_check CHECK ((vehicle_type = ANY (ARRAY['bicycle'::text, 'motorcycle'::text, 'car'::text, 'van'::text]))),
    CONSTRAINT captain_vehicles_verification_state_check CHECK ((verification_state = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text])))
);

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_json(v fulfillment.captain_vehicles) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'captainPersonId', v.captain_person_id,
        'vehicleType', v.vehicle_type,
        'plateNumber', v.plate_number,
        'makeModel', v.make_model,
        'color', v.color,
        'verificationState', v.verification_state,
        'reviewNote', v.review_note,
        'revision', v.revision,
        'updatedAt', v.updated_at
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_registry_captain(subject uuid, write_access boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
 SELECT c.person_id INTO actor FROM identity.identity_links l
 JOIN fulfillment.captains c ON c.person_id=l.person_id
 WHERE l.provider_subject=subject AND (NOT write_access OR c.active) FOR SHARE OF l,c;
 RETURN actor;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_registry_fields_valid(t text, p text, m text, c text) RETURNS boolean
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(t IN ('bicycle','motorcycle','car','van')
   AND p=btrim(p) AND char_length(p) BETWEEN 1 AND 32 AND p !~ '[[:cntrl:]]'
   AND m=btrim(m) AND char_length(m) BETWEEN 1 AND 80 AND m !~ '[[:cntrl:]]'
   AND c=btrim(c) AND char_length(c) BETWEEN 1 AND 40 AND c !~ '[[:cntrl:]]',false);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_registry_replay(actor bigint, key uuid, intent jsonb) RETURNS jsonb
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE prior fulfillment.vehicle_registry_commands;
BEGIN
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000'::uuid THEN
    RAISE EXCEPTION 'invalid request identity' USING ERRCODE='22023';
 END IF;
 SELECT * INTO prior FROM fulfillment.vehicle_registry_commands WHERE actor_id=actor AND request_id=key;
 IF FOUND THEN
    IF prior.command<>intent THEN RAISE EXCEPTION 'request identity conflict' USING ERRCODE='40001'; END IF;
    RETURN prior.result;
 END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_registry_reviewer(subject uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
 SELECT o.person_id INTO actor FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
 JOIN fulfillment.vehicle_registry_reviewers r ON r.person_id=o.person_id AND r.active
 WHERE l.provider_subject=subject FOR SHARE OF l,o,r;
 RETURN actor;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_registry_snapshot() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF TG_OP='UPDATE' AND NEW.revision=OLD.revision THEN RETURN NEW; END IF;
    INSERT INTO fulfillment.vehicle_registry_history(vehicle_id,revision,snapshot)
    VALUES (NEW.id,NEW.revision,to_jsonb(NEW));
    RETURN NEW;
END;
$$;
-- +goose StatementEnd

CREATE TABLE fulfillment.vehicle_safety_holds (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    place_request_id uuid NOT NULL,
    placed_by_operator_id bigint NOT NULL,
    placed_vehicle_revision bigint NOT NULL,
    vehicle_type text NOT NULL,
    plate_number text NOT NULL,
    make_model text NOT NULL,
    reason text NOT NULL,
    return_conditions text NOT NULL,
    placed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    release_request_id uuid,
    released_by_operator_id bigint,
    released_vehicle_revision bigint,
    release_note text,
    released_at timestamp with time zone,
    CONSTRAINT vehicle_safety_holds_check CHECK ((((released_at IS NULL) = (release_request_id IS NULL)) AND ((released_at IS NULL) = (released_by_operator_id IS NULL)) AND ((released_at IS NULL) = (released_vehicle_revision IS NULL)) AND ((released_at IS NULL) = (release_note IS NULL)))),
    CONSTRAINT vehicle_safety_holds_placed_vehicle_revision_check CHECK ((placed_vehicle_revision > 0)),
    CONSTRAINT vehicle_safety_holds_reason_check CHECK (((char_length(reason) >= 1) AND (char_length(reason) <= 500) AND (reason = btrim(reason)) AND (reason !~ '[[:cntrl:]]'::text))),
    CONSTRAINT vehicle_safety_holds_release_note_check CHECK (((release_note IS NULL) OR ((char_length(release_note) >= 1) AND (char_length(release_note) <= 500) AND (release_note = btrim(release_note)) AND (release_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT vehicle_safety_holds_released_vehicle_revision_check CHECK (((released_vehicle_revision IS NULL) OR (released_vehicle_revision > 0))),
    CONSTRAINT vehicle_safety_holds_return_conditions_check CHECK (((char_length(return_conditions) >= 1) AND (char_length(return_conditions) <= 500) AND (return_conditions = btrim(return_conditions)) AND (return_conditions !~ '[[:cntrl:]]'::text))),
    CONSTRAINT vehicle_safety_holds_vehicle_type_check CHECK ((vehicle_type = ANY (ARRAY['bicycle'::text, 'motorcycle'::text, 'car'::text, 'van'::text])))
);

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_safety_hold_json(h fulfillment.vehicle_safety_holds) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', h.id,
        'captainPersonId', h.captain_person_id,
        'active', h.released_at IS NULL,
        'placeRequestId', h.place_request_id,
        'placedByOperatorId', h.placed_by_operator_id,
        'placedVehicleRevision', h.placed_vehicle_revision,
        'vehicleType', h.vehicle_type,
        'plateNumber', h.plate_number,
        'makeModel', h.make_model,
        'reason', h.reason,
        'returnConditions', h.return_conditions,
        'placedAt', h.placed_at,
        'releaseRequestId', h.release_request_id,
        'releasedByOperatorId', h.released_by_operator_id,
        'releasedVehicleRevision', h.released_vehicle_revision,
        'releaseNote', h.release_note,
        'releasedAt', h.released_at
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_service_policy_json(service_name text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'service', h.service,
        'version', h.version,
        'policy', p.policy,
        'publishedAt', p.published_at
    )
    FROM fulfillment.vehicle_service_policy_heads h
    LEFT JOIN fulfillment.vehicle_service_policies p
        ON p.service = h.service AND p.version = h.version
    WHERE h.service = service_name;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.write_live_location(subject uuid, target bigint, session_key uuid, lat double precision, lon double precision) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; task fulfillment.deliveries%ROWTYPE;
BEGIN
    IF lat IS NULL OR lon IS NULL OR NOT (lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180) THEN RETURN 400; END IF;
    SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
    IF person IS NULL THEN RETURN 404; END IF;
    -- Use the same order lock as delivery transitions.
    PERFORM 1 FROM commerce.orders WHERE id=target AND status='ready' FOR UPDATE;
    IF NOT FOUND THEN RETURN 404; END IF;
    SELECT * INTO task FROM fulfillment.deliveries WHERE order_id=target;
    IF task.captain_id IS DISTINCT FROM person OR task.stage NOT IN ('authorized','picked_up') THEN RETURN 404; END IF;
    PERFORM 1 FROM fulfillment.captains WHERE person_id=person AND active FOR SHARE;
    IF NOT FOUND THEN RETURN 404; END IF;
    IF NOT EXISTS(SELECT FROM fulfillment.location_sessions s JOIN fulfillment.captains c ON c.person_id=s.captain_id
      WHERE s.order_id=target AND s.captain_id=person AND s.session_id=session_key
        AND s.started_at>clock_timestamp()-interval '12 hours'
        AND (c.location_revoked_at IS NULL OR s.started_at>c.location_revoked_at)) THEN RETURN 404; END IF;
    INSERT INTO fulfillment.live_locations(order_id,captain_id,latitude,longitude)
      VALUES(target,person,lat,lon)
      ON CONFLICT(order_id) DO UPDATE SET captain_id=excluded.captain_id,latitude=excluded.latitude,
        longitude=excluded.longitude,updated_at=clock_timestamp()
      WHERE fulfillment.live_locations.updated_at <= clock_timestamp()-interval '5 seconds';
    RETURN 200;
END;
$$;
-- +goose StatementEnd
