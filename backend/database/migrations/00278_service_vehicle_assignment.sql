-- +goose Up
-- Shared vehicle assignment reservation, vehicle-scoped safety holds,
-- vehicle-bound assignment documents, immutable service policies and
-- coordinated activation gate. Inactive by default with no seeded grants or rules.

CREATE TABLE fulfillment.vehicle_assignment_activation (
    id smallint PRIMARY KEY CHECK (id = 1),
    active boolean NOT NULL DEFAULT false,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    activated_by bigint REFERENCES identity.people(id),
    activated_at timestamptz,
    CHECK ((NOT active AND activated_by IS NULL AND activated_at IS NULL) OR (active AND activated_by IS NOT NULL AND activated_at IS NOT NULL))
);
INSERT INTO fulfillment.vehicle_assignment_activation(id, active, revision) VALUES (1, false, 1);

CREATE TABLE fulfillment.vehicle_safety_officers (
    person_id bigint PRIMARY KEY REFERENCES identity.people(id),
    active boolean NOT NULL DEFAULT true
);
CREATE TABLE fulfillment.vehicle_policy_publishers (
    person_id bigint PRIMARY KEY REFERENCES identity.people(id),
    active boolean NOT NULL DEFAULT true
);
CREATE TABLE fulfillment.vehicle_assignment_operators (
    person_id bigint PRIMARY KEY REFERENCES identity.people(id),
    active boolean NOT NULL DEFAULT true
);
CREATE TABLE fulfillment.vehicle_assignment_document_reviewers (
    person_id bigint PRIMARY KEY REFERENCES identity.people(id),
    active boolean NOT NULL DEFAULT true
);

CREATE TABLE fulfillment.vehicle_assignment_commands (
    actor_id bigint NOT NULL REFERENCES identity.people(id),
    request_id uuid NOT NULL CHECK (request_id <> '00000000-0000-0000-0000-000000000000'::uuid),
    scope text NOT NULL CHECK (char_length(scope) BETWEEN 1 AND 80),
    command jsonb NOT NULL,
    result jsonb NOT NULL,
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (actor_id, request_id)
);

CREATE TABLE fulfillment.vehicle_service_policy_heads (
    service text PRIMARY KEY CHECK (service IN ('store', 'ride', 'parcel')),
    version bigint NOT NULL DEFAULT 0 CHECK (version >= 0),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
INSERT INTO fulfillment.vehicle_service_policy_heads(service, version) VALUES ('store', 0), ('ride', 0), ('parcel', 0);

CREATE TABLE fulfillment.vehicle_service_policies (
    service text NOT NULL REFERENCES fulfillment.vehicle_service_policy_heads(service),
    version bigint NOT NULL CHECK (version > 0),
    policy jsonb NOT NULL,
    published_by bigint NOT NULL REFERENCES identity.people(id),
    published_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (service, version)
);

CREATE TABLE fulfillment.assignment_documents (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    captain_person_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
    vehicle_id bigint REFERENCES fulfillment.registered_vehicles(id),
    identity_revision bigint CHECK (identity_revision IS NULL OR identity_revision > 0),
    doc_type text NOT NULL CHECK (doc_type IN ('driver_license', 'vehicle_registration', 'insurance')),
    doc_number text NOT NULL CHECK (doc_number = btrim(doc_number) AND char_length(doc_number) BETWEEN 1 AND 64 AND doc_number !~ '[[:cntrl:]]'),
    expires_on date,
    state text NOT NULL DEFAULT 'pending' CHECK (state IN ('pending', 'verified', 'rejected')),
    review_note text CHECK (review_note IS NULL OR (char_length(review_note) BETWEEN 1 AND 240 AND review_note !~ '[[:cntrl:]]')),
    reviewed_by bigint REFERENCES identity.people(id),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    CHECK ((vehicle_id IS NULL) = (identity_revision IS NULL)),
    CHECK (doc_type = 'driver_license' OR vehicle_id IS NOT NULL),
    CHECK (state <> 'pending' OR review_note IS NULL),
    CHECK (state <> 'rejected' OR review_note IS NOT NULL)
);
CREATE INDEX assignment_documents_captain_idx ON fulfillment.assignment_documents(captain_person_id, id DESC);
CREATE INDEX assignment_documents_vehicle_idx ON fulfillment.assignment_documents(vehicle_id, id DESC) WHERE vehicle_id IS NOT NULL;

CREATE TABLE fulfillment.registered_vehicle_holds (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    vehicle_id bigint NOT NULL REFERENCES fulfillment.registered_vehicles(id),
    identity_revision bigint NOT NULL CHECK (identity_revision > 0),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    reason text NOT NULL CHECK (char_length(reason) BETWEEN 1 AND 500 AND reason = btrim(reason) AND reason !~ '[[:cntrl:]]'),
    return_conditions text NOT NULL CHECK (char_length(return_conditions) BETWEEN 1 AND 500 AND return_conditions = btrim(return_conditions) AND return_conditions !~ '[[:cntrl:]]'),
    placed_by bigint NOT NULL REFERENCES identity.people(id),
    placed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    release_note text CHECK (release_note IS NULL OR (char_length(release_note) BETWEEN 1 AND 500 AND release_note = btrim(release_note) AND release_note !~ '[[:cntrl:]]')),
    released_by bigint REFERENCES identity.people(id),
    released_at timestamptz,
    CHECK ((released_at IS NULL) = (release_note IS NULL) AND (released_at IS NULL) = (released_by IS NULL))
);
CREATE UNIQUE INDEX registered_vehicle_holds_active_vehicle_idx
    ON fulfillment.registered_vehicle_holds(vehicle_id)
    WHERE released_at IS NULL;
CREATE INDEX registered_vehicle_holds_vehicle_idx ON fulfillment.registered_vehicle_holds(vehicle_id, id DESC);

CREATE TABLE fulfillment.legacy_active_task_inventory (
    kind text NOT NULL CHECK (kind IN ('store', 'ride', 'parcel')),
    task_id bigint NOT NULL CHECK (task_id > 0),
    captain_person_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    resolved_at timestamptz,
    PRIMARY KEY (kind, task_id)
);

CREATE TABLE fulfillment.legacy_vehicle_hold_bindings (
    legacy_hold_id bigint PRIMARY KEY REFERENCES fulfillment.vehicle_safety_holds(id),
    vehicle_id bigint NOT NULL REFERENCES fulfillment.registered_vehicles(id),
    identity_revision bigint NOT NULL CHECK (identity_revision > 0),
    note text NOT NULL CHECK (char_length(note) BETWEEN 1 AND 500 AND note = btrim(note) AND note !~ '[[:cntrl:]]'),
    reconciled_by bigint NOT NULL REFERENCES identity.people(id),
    reconciled_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE TABLE fulfillment.vehicle_assignment_reservations (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    kind text NOT NULL CHECK (kind IN ('store', 'ride', 'parcel')),
    task_id bigint NOT NULL CHECK (task_id > 0),
    claim_revision bigint NOT NULL CHECK (claim_revision > 0),
    captain_person_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
    vehicle_id bigint NOT NULL REFERENCES fulfillment.registered_vehicles(id),
    selection_revision bigint NOT NULL CHECK (selection_revision > 0),
    identity_revision bigint NOT NULL CHECK (identity_revision > 0),
    policy_version bigint NOT NULL CHECK (policy_version > 0),
    released_at timestamptz,
    release_outcome text CHECK (release_outcome IS NULL OR char_length(release_outcome) BETWEEN 1 AND 64),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (kind, task_id, claim_revision),
    CHECK ((released_at IS NULL) = (release_outcome IS NULL))
);
CREATE UNIQUE INDEX vehicle_assignment_active_task_idx
    ON fulfillment.vehicle_assignment_reservations(kind, task_id)
    WHERE released_at IS NULL;
CREATE UNIQUE INDEX vehicle_assignment_active_captain_idx
    ON fulfillment.vehicle_assignment_reservations(captain_person_id)
    WHERE released_at IS NULL;
CREATE UNIQUE INDEX vehicle_assignment_active_vehicle_idx
    ON fulfillment.vehicle_assignment_reservations(vehicle_id)
    WHERE released_at IS NULL;

ALTER TABLE fulfillment.deliveries
    ADD COLUMN reservation_id bigint REFERENCES fulfillment.vehicle_assignment_reservations(id),
    ADD COLUMN target_vehicle_id bigint REFERENCES fulfillment.registered_vehicles(id),
    ADD COLUMN target_selection_revision bigint CHECK (target_selection_revision IS NULL OR target_selection_revision > 0),
    ADD COLUMN target_identity_revision bigint CHECK (target_identity_revision IS NULL OR target_identity_revision > 0);
ALTER TABLE mobility.rides
    ADD COLUMN reservation_id bigint REFERENCES fulfillment.vehicle_assignment_reservations(id);
ALTER TABLE logistics.parcel_requests
    ADD COLUMN reservation_id bigint REFERENCES fulfillment.vehicle_assignment_reservations(id);

-- Guard identity-field edits on any actively reserved vehicle (including legacy sync).
-- +goose StatementBegin
CREATE FUNCTION fulfillment.guard_reserved_vehicle_identity()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
CREATE TRIGGER guard_reserved_vehicle_identity
    BEFORE UPDATE OF vehicle_type, plate_number, make_model ON fulfillment.registered_vehicles
    FOR EACH ROW EXECUTE FUNCTION fulfillment.guard_reserved_vehicle_identity();

-- Internal authorization & replay helpers
-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_assignment_active()
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT active FROM fulfillment.vehicle_assignment_activation WHERE id = 1;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.vehicle_assignment_actor(subject uuid, required_role text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
CREATE FUNCTION fulfillment.vehicle_assignment_replay(actor bigint, key uuid, scope_name text, intent jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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

-- +goose StatementBegin
CREATE FUNCTION fulfillment.assignment_document_json(d fulfillment.assignment_documents)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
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
CREATE FUNCTION fulfillment.registered_vehicle_hold_json(h fulfillment.registered_vehicle_holds)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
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
CREATE FUNCTION fulfillment.legacy_vehicle_hold_binding_json(b fulfillment.legacy_vehicle_hold_bindings)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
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
CREATE FUNCTION fulfillment.vehicle_service_policy_json(service_name text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
CREATE FUNCTION fulfillment.validate_vehicle_service_policy(service_name text, rules jsonb)
RETURNS void LANGUAGE plpgsql STABLE SET search_path = pg_catalog AS $$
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
    IF service_name NOT IN ('store', 'ride', 'parcel') THEN
        RAISE EXCEPTION 'invalid service' USING ERRCODE = '22023';
    END IF;
    IF rules IS NULL OR jsonb_typeof(rules) <> 'object' THEN
        RAISE EXCEPTION 'invalid policy object' USING ERRCODE = '22023';
    END IF;
    IF NOT (rules ? 'vehicleTypes' AND rules ? 'documents' AND rules ? 'timeZone') THEN
        RAISE EXCEPTION 'missing required policy fields' USING ERRCODE = '22023';
    END IF;
    v_types := rules -> 'vehicleTypes';
    v_docs := rules -> 'documents';
    v_tz := rules ->> 'timeZone';
    IF jsonb_typeof(v_types) <> 'array' OR jsonb_array_length(v_types) > 4 THEN
        RAISE EXCEPTION 'invalid vehicleTypes' USING ERRCODE = '22023';
    END IF;
    FOR v_type IN SELECT jsonb_array_elements_text(v_types) LOOP
        IF v_type NOT IN ('bicycle', 'motorcycle', 'car', 'van') THEN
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
        IF jsonb_typeof(v_item) <> 'object' OR NOT (v_item ? 'type' AND v_item ? 'expiry') THEN
            RAISE EXCEPTION 'invalid document rule' USING ERRCODE = '22023';
        END IF;
        v_type := v_item ->> 'type';
        v_expiry := v_item ->> 'expiry';
        IF v_type NOT IN ('driver_license', 'vehicle_registration', 'insurance')
           OR v_expiry NOT IN ('ignore', 'inclusive', 'exclusive')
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
                IF v_type NOT IN ('bicycle', 'motorcycle', 'car', 'van') THEN
                    RAISE EXCEPTION 'invalid ride class vehicle type' USING ERRCODE = '22023';
                END IF;
            END LOOP;
        END LOOP;
    END IF;
END;
$$;
-- +goose StatementEnd

-- Evaluate policy & evidence under the caller's shared registry lock.
-- +goose StatementBegin
CREATE FUNCTION fulfillment.check_vehicle_assignment_policy(
    service_name text,
    v fulfillment.registered_vehicles,
    ride_class text DEFAULT NULL
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
    WHERE service = service_name FOR SHARE;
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
        SELECT EXISTS (
            SELECT 1 FROM fulfillment.assignment_documents d
            WHERE d.captain_person_id = v.captain_person_id
              AND d.doc_type = v_doc_type
              AND d.state = 'verified'
              AND (
                  (v_doc_type = 'driver_license' AND d.vehicle_id IS NULL)
                  OR (v_doc_type <> 'driver_license' AND d.vehicle_id = v.id AND d.identity_revision = v.identity_revision)
              )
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

-- Private reservation authority invoked only by owning task transitions.
-- +goose StatementBegin
CREATE FUNCTION fulfillment.reserve_vehicle_assignment(
    task_kind text,
    p_task_id bigint,
    p_claim_revision bigint,
    p_captain bigint,
    p_vehicle_id bigint,
    p_selection_revision bigint,
    p_identity_revision bigint,
    p_ride_class text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    existing fulfillment.vehicle_assignment_reservations;
    sel fulfillment.vehicle_registry_selections;
    v fulfillment.registered_vehicles;
    pol_ver bigint;
    created fulfillment.vehicle_assignment_reservations;
BEGIN
    IF task_kind NOT IN ('store', 'ride', 'parcel') OR p_task_id IS NULL OR p_task_id < 1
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
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.finish_vehicle_assignment(
    task_kind text,
    p_task_id bigint,
    p_reservation_id bigint,
    p_outcome text
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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

-- Public/runtime RPCs matching OpenAPI contracts
-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_captain_vehicle_assignment_context(subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
CREATE FUNCTION fulfillment.list_captain_assignment_documents(subject uuid, p_vehicle_id bigint, before_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
CREATE FUNCTION fulfillment.submit_captain_assignment_document(
    subject uuid,
    request_id uuid,
    p_vehicle_id bigint,
    p_identity_revision bigint,
    p_doc_type text,
    p_doc_number text,
    p_expires_on date,
    p_expected_revision bigint
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
    IF p_doc_type NOT IN ('driver_license', 'vehicle_registration', 'insurance')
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

    PERFORM pg_advisory_xact_lock_shared(81312, 1);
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
CREATE FUNCTION fulfillment.list_captain_registered_vehicle_holds(subject uuid, p_vehicle_id bigint, before_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
CREATE FUNCTION fulfillment.list_operator_assignment_documents(subject uuid, p_captain_id bigint, p_vehicle_id bigint, before_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
CREATE FUNCTION fulfillment.review_assignment_document(
    subject uuid,
    request_id uuid,
    p_doc_id bigint,
    p_expected_revision bigint,
    p_decision text,
    p_note text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
    IF p_decision NOT IN ('verified', 'rejected') OR p_expected_revision IS NULL OR p_expected_revision < 1
       OR (norm_note IS NOT NULL AND (char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]'))
       OR (p_decision = 'rejected' AND norm_note IS NULL) THEN
        RAISE EXCEPTION 'invalid document review' USING ERRCODE = '22023';
    END IF;
    intent := jsonb_build_object('documentId', p_doc_id, 'revision', p_expected_revision, 'decision', p_decision, 'note', norm_note);
    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.va_cmd:' || actor::text || ':' || request_id::text, 0));
    replay := fulfillment.vehicle_assignment_replay(actor, request_id, 'review_document', intent);
    IF replay IS NOT NULL THEN RETURN replay; END IF;

    SELECT * INTO doc FROM fulfillment.assignment_documents WHERE id = p_doc_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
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
CREATE FUNCTION fulfillment.place_registered_vehicle_hold(
    subject uuid,
    request_id uuid,
    p_vehicle_id bigint,
    p_identity_revision bigint,
    p_reason text,
    p_return_conditions text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
CREATE FUNCTION fulfillment.list_operator_registered_vehicle_holds(subject uuid, p_vehicle_id bigint, before_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
CREATE FUNCTION fulfillment.release_registered_vehicle_hold(
    subject uuid,
    request_id uuid,
    p_hold_id bigint,
    p_expected_revision bigint,
    p_note text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
CREATE FUNCTION fulfillment.reconcile_legacy_vehicle_hold(
    subject uuid,
    request_id uuid,
    p_hold_id bigint,
    p_vehicle_id bigint,
    p_identity_revision bigint,
    p_note text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
CREATE FUNCTION fulfillment.get_captain_vehicle_service_policy(subject uuid, service_name text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE cap_id bigint;
BEGIN
    cap_id := fulfillment.vehicle_registry_captain(subject, false);
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    IF service_name NOT IN ('store', 'ride', 'parcel') THEN
        RAISE EXCEPTION 'invalid service' USING ERRCODE = '22023';
    END IF;
    RETURN fulfillment.vehicle_service_policy_json(service_name);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.get_operator_vehicle_service_policy(subject uuid, service_name text)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE actor bigint;
BEGIN
    actor := fulfillment.vehicle_assignment_actor(subject, 'policy');
    IF actor IS NULL THEN RAISE EXCEPTION 'policy publisher grant required' USING ERRCODE = '42501'; END IF;
    IF service_name NOT IN ('store', 'ride', 'parcel') THEN
        RAISE EXCEPTION 'invalid service' USING ERRCODE = '22023';
    END IF;
    RETURN fulfillment.vehicle_service_policy_json(service_name);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION fulfillment.publish_vehicle_service_policy(
    subject uuid,
    request_id uuid,
    service_name text,
    expected_version bigint,
    rules jsonb
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
CREATE FUNCTION fulfillment.get_vehicle_assignment_activation(subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
CREATE FUNCTION fulfillment.activate_vehicle_assignment(
    subject uuid,
    request_id uuid,
    expected_revision bigint
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
    IF EXISTS (SELECT 1 FROM fulfillment.vehicle_service_policy_heads WHERE version = 0) THEN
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

-- Update ride_json and parcel_json to include captured vehicle binding when present.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.ride_json(r mobility.rides)
RETURNS jsonb LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
        'id', r.id, 'customerPersonId', r.customer_person_id,
        'captainPersonId', r.captain_person_id, 'pickupAreaId', r.pickup_area_id,
        'pickupAddress', r.pickup_address, 'pickupAccessNote', r.pickup_access_note,
        'pickupLatitude', r.pickup_latitude, 'pickupLongitude', r.pickup_longitude,
        'dropoffAreaId', r.dropoff_area_id, 'dropoffAddress', r.dropoff_address,
        'dropoffAccessNote', r.dropoff_access_note, 'dropoffLatitude', r.dropoff_latitude,
        'dropoffLongitude', r.dropoff_longitude, 'vehicleClass', r.vehicle_class, 'status', r.status,
        'fareMinor', r.fare_minor, 'fareCurrency', r.fare_currency,
        'fareApproved', r.fare_approved_revision IS NOT NULL, 'rating', r.rating,
        'revision', r.revision, 'createdAt', r.created_at, 'updatedAt', r.updated_at
    ) || coalesce((
        SELECT jsonb_build_object(
            'vehicleId', vr.vehicle_id,
            'selectionRevision', vr.selection_revision,
            'identityRevision', vr.identity_revision
        )
        FROM fulfillment.vehicle_assignment_reservations vr
        WHERE vr.id = r.reservation_id
    ), '{}'::jsonb);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.parcel_json(p logistics.parcel_requests) RETURNS jsonb
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
        'id', p.id, 'customerPersonId', p.customer_person_id, 'captainPersonId', p.captain_person_id,
        'pickupAreaId', p.pickup_area_id, 'pickupAddress', p.pickup_address,
        'pickupAccessNote', p.pickup_access_note, 'pickupLatitude', p.pickup_latitude, 'pickupLongitude', p.pickup_longitude,
        'dropoffAreaId', p.dropoff_area_id, 'dropoffAddress', p.dropoff_address,
        'dropoffAccessNote', p.dropoff_access_note, 'dropoffLatitude', p.dropoff_latitude, 'dropoffLongitude', p.dropoff_longitude,
        'recipientName', p.recipient_name, 'parcelDescription', p.parcel_description,
        'itemType', p.item_type, 'sizeClass', p.size_class, 'weightGrams', p.weight_grams, 'fragile', p.fragile,
        'status', p.status, 'quoteMinor', p.quote_minor, 'quoteCurrency', p.quote_currency, 'quoteExpiresAt', p.quote_expires_at,
        'operatorNote', p.operator_note, 'quoteApproved', p.quote_approved_revision IS NOT NULL,
        'exceptionReason', p.exception_reason, 'exceptionNote', p.exception_note, 'exceptionCount', p.exception_count,
        'exceptionAt', p.exception_at, 'revision', p.revision, 'createdAt', p.created_at, 'updatedAt', p.updated_at,
        'parcelPolicyVersion', p.parcel_policy_version,
        'parcelPolicyReturnReasons', (SELECT to_jsonb(v.return_reasons)
            FROM logistics.parcel_policy_versions v WHERE v.version = p.parcel_policy_version)
    ) || coalesce((
        SELECT jsonb_build_object(
            'vehicleId', vr.vehicle_id,
            'selectionRevision', vr.selection_revision,
            'identityRevision', vr.identity_revision
        )
        FROM fulfillment.vehicle_assignment_reservations vr
        WHERE vr.id = p.reservation_id
    ), '{}'::jsonb);
$$;
-- +goose StatementEnd

-- Gated Store transition overload + backward-compatible 5-arg wrapper
-- +goose StatementBegin
CREATE FUNCTION fulfillment.transition_with_vehicle(
    subject uuid,
    target_order bigint,
    expected bigint,
    action text,
    target_store bigint,
    p_vehicle_id bigint,
    p_selection_revision bigint,
    p_identity_revision bigint
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
        ) THEN RETURN ord.revision; END IF;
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
                 ))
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
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.transition(
    subject uuid, target_order bigint, expected bigint, action text, target_store bigint
) RETURNS bigint LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT fulfillment.transition_with_vehicle(subject, target_order, expected, action, target_store, NULL, NULL, NULL);
$$;
-- +goose StatementEnd

-- Gated Ride transition overload + backward-compatible 4-arg wrapper
-- +goose StatementBegin
CREATE FUNCTION mobility.captain_transition_ride_with_vehicle(
    subject uuid,
    target_id bigint,
    expected_revision bigint,
    action text,
    p_vehicle_id bigint,
    p_selection_revision bigint,
    p_identity_revision bigint
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
    available_until timestamptz;
    existing mobility.rides;
    gate_active boolean;
    receipt jsonb;
    res_id bigint;
BEGIN
    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    SELECT c.person_id, c.available_until INTO cap_id, available_until
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject
    FOR SHARE OF c;
    IF cap_id IS NULL THEN RETURN NULL; END IF;
    SELECT * INTO existing FROM mobility.rides WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF action = 'accept' THEN
        IF available_until IS NULL OR available_until <= clock_timestamp() THEN
            RAISE EXCEPTION 'captain is unavailable for new offers' USING ERRCODE = '40001';
        END IF;
        PERFORM 1 FROM fulfillment.captain_vehicles v
        WHERE v.captain_person_id = cap_id FOR SHARE;
        IF EXISTS (
            SELECT 1 FROM fulfillment.vehicle_safety_holds h
            WHERE h.captain_person_id = cap_id AND h.released_at IS NULL
        ) THEN
            RAISE EXCEPTION 'captain vehicle is under safety hold' USING ERRCODE = '40001';
        END IF;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'ride revision conflict' USING ERRCODE = '40001';
    END IF;
    IF action = 'accept' AND existing.status = 'requested' THEN
        IF existing.fare_approved_revision IS DISTINCT FROM existing.revision THEN
            RAISE EXCEPTION 'ride fare not approved' USING ERRCODE = '40001';
        END IF;
        BEGIN
            PERFORM geography.require_active_service_areas(existing.pickup_area_id, existing.dropoff_area_id);
        EXCEPTION WHEN invalid_parameter_value THEN
            RAISE EXCEPTION 'ride service area unavailable' USING ERRCODE = '40001';
        END;
        res_id := NULL;
        IF gate_active THEN
            IF p_vehicle_id IS NULL OR p_selection_revision IS NULL OR p_identity_revision IS NULL THEN
                RAISE EXCEPTION 'vehicle binding required after activation' USING ERRCODE = '40001';
            END IF;
            receipt := fulfillment.reserve_vehicle_assignment(
                'ride', target_id, existing.revision + 1, cap_id,
                p_vehicle_id, p_selection_revision, p_identity_revision, existing.vehicle_class
            );
            res_id := (receipt ->> 'reservationId')::bigint;
        END IF;
        UPDATE mobility.rides
        SET status = 'assigned', captain_person_id = cap_id, reservation_id = res_id,
            revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'arrive' AND existing.status = 'assigned' AND existing.captain_person_id = cap_id THEN
        UPDATE mobility.rides
        SET status = 'arrived', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'start' AND existing.status = 'arrived' AND existing.captain_person_id = cap_id THEN
        UPDATE mobility.rides
        SET status = 'in_progress', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'complete' AND existing.status = 'in_progress' AND existing.captain_person_id = cap_id THEN
        PERFORM fulfillment.finish_vehicle_assignment('ride', target_id, existing.reservation_id, 'completed');
        UPDATE mobility.rides
        SET status = 'completed', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSE
        RAISE EXCEPTION 'invalid ride transition' USING ERRCODE = '22023';
    END IF;
    RETURN mobility.ride_json(existing);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.captain_transition_ride(
    subject uuid, target_id bigint, expected_revision bigint, action text
) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT mobility.captain_transition_ride_with_vehicle(subject, target_id, expected_revision, action, NULL, NULL, NULL);
$$;
-- +goose StatementEnd

-- Gated Parcel transition overload + backward-compatible 4-arg wrapper
-- +goose StatementBegin
CREATE FUNCTION logistics.captain_transition_parcel_with_vehicle(
    subject uuid,
    target_id bigint,
    expected_revision bigint,
    action text,
    p_vehicle_id bigint,
    p_selection_revision bigint,
    p_identity_revision bigint
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
    available_until timestamptz;
    existing logistics.parcel_requests;
    gate_active boolean;
    receipt jsonb;
    res_id bigint;
BEGIN
    IF action = 'deliver' THEN
        RAISE EXCEPTION 'customer confirmation required' USING ERRCODE = '40001';
    END IF;
    SELECT active INTO gate_active FROM fulfillment.vehicle_assignment_activation WHERE id = 1 FOR SHARE;
    SELECT c.person_id, c.available_until INTO cap_id, available_until
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject
    FOR SHARE OF c;
    IF cap_id IS NULL THEN
        RAISE EXCEPTION 'captain role required' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF action = 'accept' THEN
        IF available_until IS NULL OR available_until <= clock_timestamp() THEN
            RAISE EXCEPTION 'captain is unavailable for new offers' USING ERRCODE = '40001';
        END IF;
        PERFORM 1 FROM fulfillment.captain_vehicles v
        WHERE v.captain_person_id = cap_id FOR SHARE;
        IF EXISTS (
            SELECT 1 FROM fulfillment.vehicle_safety_holds h
            WHERE h.captain_person_id = cap_id AND h.released_at IS NULL
        ) THEN
            RAISE EXCEPTION 'captain vehicle is under safety hold' USING ERRCODE = '40001';
        END IF;
    END IF;
    IF action = 'accept' AND existing.quote_expires_at IS NOT NULL AND existing.quote_expires_at <= clock_timestamp() THEN
        RAISE EXCEPTION 'parcel quote expired' USING ERRCODE = '40001';
    END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'parcel revision conflict' USING ERRCODE = '40001';
    END IF;
    IF action = 'accept'
       AND existing.status = 'quoted' AND existing.quote_minor IS NOT NULL
       AND existing.captain_person_id IS NULL AND existing.quote_approved_revision = existing.revision
       AND (existing.quote_expires_at IS NULL OR existing.quote_expires_at > clock_timestamp()) THEN
        BEGIN
            PERFORM geography.require_active_service_areas(existing.pickup_area_id, existing.dropoff_area_id);
        EXCEPTION WHEN invalid_parameter_value THEN
            RAISE EXCEPTION 'parcel service area unavailable' USING ERRCODE = '40001';
        END;
        res_id := NULL;
        IF gate_active THEN
            IF p_vehicle_id IS NULL OR p_selection_revision IS NULL OR p_identity_revision IS NULL THEN
                RAISE EXCEPTION 'vehicle binding required after activation' USING ERRCODE = '40001';
            END IF;
            receipt := fulfillment.reserve_vehicle_assignment(
                'parcel', target_id, existing.revision + 1, cap_id,
                p_vehicle_id, p_selection_revision, p_identity_revision, NULL
            );
            res_id := (receipt ->> 'reservationId')::bigint;
        END IF;
        UPDATE logistics.parcel_requests
        SET status = 'accepted', captain_person_id = cap_id, reservation_id = res_id,
            revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'pickup' AND existing.status = 'accepted' AND existing.captain_person_id = cap_id THEN
        UPDATE logistics.parcel_requests
        SET status = 'in_transit', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'retry_delivery' AND existing.status = 'exception' AND existing.captain_person_id = cap_id THEN
        UPDATE logistics.parcel_requests
        SET status = 'in_transit', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'mark_returned' AND existing.status = 'exception' AND existing.captain_person_id = cap_id THEN
        PERFORM fulfillment.finish_vehicle_assignment('parcel', target_id, existing.reservation_id, 'returned');
        UPDATE logistics.parcel_requests
        SET status = 'returned', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSE
        RAISE EXCEPTION 'invalid parcel transition' USING ERRCODE = '22023';
    END IF;
    RETURN logistics.parcel_json(existing);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.captain_transition_parcel(
    subject uuid, target_id bigint, expected_revision bigint, action text
) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT logistics.captain_transition_parcel_with_vehicle(subject, target_id, expected_revision, action, NULL, NULL, NULL);
$$;
-- +goose StatementEnd

-- Release parcel reservation when operator resolves an exception to returned/cancelled.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.operator_resolve_parcel_exception(
    target_id bigint,
    expected_revision bigint,
    next_status text,
    note text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    existing logistics.parcel_requests;
    norm_note text := btrim(coalesce(note, ''));
BEGIN
    IF next_status IS NULL OR next_status NOT IN ('returned', 'cancelled') THEN
        RAISE EXCEPTION 'invalid operator parcel exception resolution' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid operator note' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision OR existing.status <> 'exception' THEN
        RAISE EXCEPTION 'parcel revision or exception status conflict' USING ERRCODE = '40001';
    END IF;
    PERFORM fulfillment.finish_vehicle_assignment('parcel', target_id, existing.reservation_id, next_status);
    UPDATE logistics.parcel_requests
    SET status = next_status, operator_note = norm_note,
        revision = revision + 1, updated_at = clock_timestamp()
    WHERE id = target_id RETURNING * INTO existing;
    RETURN logistics.parcel_json(existing);
END;
$$;
-- +goose StatementEnd

-- Release parcel reservation when customer confirms delivery.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.confirm_customer_parcel_delivery(
    subject uuid,
    target_id bigint,
    expected_revision bigint,
    proof text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    person bigint;
    p logistics.parcel_requests%ROWTYPE;
BEGIN
    SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject = subject FOR SHARE;
    IF person IS NULL THEN RETURN NULL; END IF;
    SELECT * INTO p FROM logistics.parcel_requests WHERE id = target_id AND customer_person_id = person FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF expected_revision IS NULL OR expected_revision < 1 OR expected_revision = 9223372036854775807
       OR proof IS NULL OR proof !~ '^[0-9a-f]{8}$' THEN
        RAISE EXCEPTION 'invalid confirmation' USING ERRCODE = '22023';
    END IF;
    IF p.status = 'delivered' AND p.revision = expected_revision + 1 THEN RETURN logistics.parcel_json(p); END IF;
    IF p.status <> 'in_transit' OR p.revision <> expected_revision THEN
        RAISE EXCEPTION 'parcel changed' USING ERRCODE = '40001';
    END IF;
    IF p.proof_retry_after > clock_timestamp() THEN RETURN '{"proofRejected":true}'::jsonb; END IF;
    IF p.handoff_code IS DISTINCT FROM proof THEN
        UPDATE logistics.parcel_requests SET proof_retry_after = clock_timestamp() + interval '3 seconds' WHERE id = target_id;
        RETURN '{"proofRejected":true}'::jsonb;
    END IF;
    PERFORM fulfillment.finish_vehicle_assignment('parcel', target_id, p.reservation_id, 'delivered');
    UPDATE logistics.parcel_requests SET status = 'delivered', revision = revision + 1, updated_at = clock_timestamp()
    WHERE id = target_id RETURNING * INTO p;
    RETURN logistics.parcel_json(p);
END;
$$;
-- +goose StatementEnd

-- Update targeted Store offer to capture selected vehicle and revisions when gate is active.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION fulfillment.offer_to_bthwani_captain(
    subject uuid,
    target_store bigint,
    target_order bigint,
    expected bigint,
    selected_captain bigint
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    actor bigint;
    owner_person bigint;
    ord commerce.orders%ROWTYPE;
    task fulfillment.deliveries%ROWTYPE;
    next_revision bigint;
    gate_active boolean;
    sel fulfillment.vehicle_registry_selections;
    v fulfillment.registered_vehicles;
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
            (task.stage = 'offered' AND task.offer_expires_at <= clock_timestamp())) THEN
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
        PERFORM pg_advisory_xact_lock_shared(81312, 1);
        SELECT * INTO sel FROM fulfillment.vehicle_registry_selections
        WHERE captain_person_id = selected_captain;
        IF NOT FOUND OR sel.vehicle_id IS NULL THEN RETURN -1; END IF;
        SELECT * INTO v FROM fulfillment.registered_vehicles WHERE id = sel.vehicle_id;
        IF NOT FOUND OR v.captain_person_id <> selected_captain OR v.verification_state <> 'verified' THEN
            RETURN -1;
        END IF;
        IF EXISTS (
            SELECT 1 FROM fulfillment.registered_vehicle_holds h
            WHERE h.vehicle_id = v.id AND h.released_at IS NULL
        ) THEN RETURN -1; END IF;
        PERFORM fulfillment.check_vehicle_assignment_policy('store', v, NULL);
        t_vid := v.id;
        t_srev := sel.revision;
        t_irev := v.identity_revision;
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

-- Privileges
REVOKE ALL ON TABLE
    fulfillment.vehicle_assignment_activation,
    fulfillment.vehicle_safety_officers,
    fulfillment.vehicle_policy_publishers,
    fulfillment.vehicle_assignment_operators,
    fulfillment.vehicle_assignment_document_reviewers,
    fulfillment.vehicle_assignment_commands,
    fulfillment.vehicle_service_policy_heads,
    fulfillment.vehicle_service_policies,
    fulfillment.assignment_documents,
    fulfillment.registered_vehicle_holds,
    fulfillment.legacy_active_task_inventory,
    fulfillment.legacy_vehicle_hold_bindings,
    fulfillment.vehicle_assignment_reservations
FROM PUBLIC, scope_runtime;

REVOKE ALL ON SEQUENCE
    fulfillment.assignment_documents_id_seq,
    fulfillment.registered_vehicle_holds_id_seq,
    fulfillment.vehicle_assignment_reservations_id_seq
FROM PUBLIC, scope_runtime;

REVOKE ALL ON FUNCTION
    fulfillment.guard_reserved_vehicle_identity(),
    fulfillment.vehicle_assignment_active(),
    fulfillment.vehicle_assignment_actor(uuid, text),
    fulfillment.vehicle_assignment_replay(bigint, uuid, text, jsonb),
    fulfillment.assignment_document_json(fulfillment.assignment_documents),
    fulfillment.registered_vehicle_hold_json(fulfillment.registered_vehicle_holds),
    fulfillment.legacy_vehicle_hold_binding_json(fulfillment.legacy_vehicle_hold_bindings),
    fulfillment.vehicle_service_policy_json(text),
    fulfillment.validate_vehicle_service_policy(text, jsonb),
    fulfillment.check_vehicle_assignment_policy(text, fulfillment.registered_vehicles, text),
    fulfillment.reserve_vehicle_assignment(text, bigint, bigint, bigint, bigint, bigint, bigint, text),
    fulfillment.finish_vehicle_assignment(text, bigint, bigint, text)
FROM PUBLIC, scope_runtime;

REVOKE ALL ON FUNCTION
    fulfillment.get_captain_vehicle_assignment_context(uuid),
    fulfillment.list_captain_assignment_documents(uuid, bigint, bigint),
    fulfillment.submit_captain_assignment_document(uuid, uuid, bigint, bigint, text, text, date, bigint),
    fulfillment.list_captain_registered_vehicle_holds(uuid, bigint, bigint),
    fulfillment.list_operator_assignment_documents(uuid, bigint, bigint, bigint),
    fulfillment.review_assignment_document(uuid, uuid, bigint, bigint, text, text),
    fulfillment.place_registered_vehicle_hold(uuid, uuid, bigint, bigint, text, text),
    fulfillment.list_operator_registered_vehicle_holds(uuid, bigint, bigint),
    fulfillment.release_registered_vehicle_hold(uuid, uuid, bigint, bigint, text),
    fulfillment.reconcile_legacy_vehicle_hold(uuid, uuid, bigint, bigint, bigint, text),
    fulfillment.get_captain_vehicle_service_policy(uuid, text),
    fulfillment.get_operator_vehicle_service_policy(uuid, text),
    fulfillment.publish_vehicle_service_policy(uuid, uuid, text, bigint, jsonb),
    fulfillment.get_vehicle_assignment_activation(uuid),
    fulfillment.activate_vehicle_assignment(uuid, uuid, bigint),
    fulfillment.transition_with_vehicle(uuid, bigint, bigint, text, bigint, bigint, bigint, bigint),
    mobility.captain_transition_ride_with_vehicle(uuid, bigint, bigint, text, bigint, bigint, bigint),
    logistics.captain_transition_parcel_with_vehicle(uuid, bigint, bigint, text, bigint, bigint, bigint)
FROM PUBLIC;

GRANT EXECUTE ON FUNCTION
    fulfillment.get_captain_vehicle_assignment_context(uuid),
    fulfillment.list_captain_assignment_documents(uuid, bigint, bigint),
    fulfillment.submit_captain_assignment_document(uuid, uuid, bigint, bigint, text, text, date, bigint),
    fulfillment.list_captain_registered_vehicle_holds(uuid, bigint, bigint),
    fulfillment.list_operator_assignment_documents(uuid, bigint, bigint, bigint),
    fulfillment.review_assignment_document(uuid, uuid, bigint, bigint, text, text),
    fulfillment.place_registered_vehicle_hold(uuid, uuid, bigint, bigint, text, text),
    fulfillment.list_operator_registered_vehicle_holds(uuid, bigint, bigint),
    fulfillment.release_registered_vehicle_hold(uuid, uuid, bigint, bigint, text),
    fulfillment.reconcile_legacy_vehicle_hold(uuid, uuid, bigint, bigint, bigint, text),
    fulfillment.get_captain_vehicle_service_policy(uuid, text),
    fulfillment.get_operator_vehicle_service_policy(uuid, text),
    fulfillment.publish_vehicle_service_policy(uuid, uuid, text, bigint, jsonb),
    fulfillment.get_vehicle_assignment_activation(uuid),
    fulfillment.activate_vehicle_assignment(uuid, uuid, bigint),
    fulfillment.transition_with_vehicle(uuid, bigint, bigint, text, bigint, bigint, bigint, bigint),
    mobility.captain_transition_ride_with_vehicle(uuid, bigint, bigint, text, bigint, bigint, bigint),
    logistics.captain_transition_parcel_with_vehicle(uuid, bigint, bigint, text, bigint, bigint, bigint)
TO scope_runtime;

-- +goose Down
-- Forward recovery preserves reservations, holds, policies and inventory.
