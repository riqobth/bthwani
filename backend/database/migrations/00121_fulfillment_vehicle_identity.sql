-- +goose Up
SET LOCAL check_function_bodies = off;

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
REVOKE ALL ON FUNCTION fulfillment.guard_reserved_vehicle_identity() FROM PUBLIC;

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
REVOKE ALL ON FUNCTION fulfillment.list_vehicle_identity_authorities(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.list_vehicle_identity_authorities(subject uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION fulfillment.vehicle_registry_captain(subject uuid, write_access boolean) FROM PUBLIC;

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
REVOKE ALL ON FUNCTION fulfillment.vehicle_registry_fields_valid(t text, p text, m text, c text) FROM PUBLIC;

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
REVOKE ALL ON FUNCTION fulfillment.vehicle_registry_replay(actor bigint, key uuid, intent jsonb) FROM PUBLIC;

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
REVOKE ALL ON FUNCTION fulfillment.vehicle_registry_snapshot() FROM PUBLIC;
