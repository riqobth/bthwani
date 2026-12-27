-- +goose Up
SET LOCAL check_function_bodies = off;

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
REVOKE ALL ON FUNCTION fulfillment.list_vehicle_registry_reviews(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_vehicle_registry_reviews(subject uuid, before_id bigint) TO scope_runtime;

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
REVOKE ALL ON FUNCTION fulfillment.operator_review_vehicle(target_captain bigint, expected_revision bigint, next_state text, note text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.operator_review_vehicle(target_captain bigint, expected_revision bigint, next_state text, note text) TO scope_runtime;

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
REVOKE ALL ON FUNCTION fulfillment.review_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_revision bigint, decision text, note text, identity_namespace text, identity_reference text, canonical_vehicle_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.review_registered_vehicle(subject uuid, request_id uuid, vehicle_id bigint, expected_revision bigint, decision text, note text, identity_namespace text, identity_reference text, canonical_vehicle_id bigint) TO scope_runtime;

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
REVOKE ALL ON FUNCTION fulfillment.vehicle_registry_reviewer(subject uuid) FROM PUBLIC;
