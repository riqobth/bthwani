-- +goose Up
CREATE OR REPLACE VIEW operators.captain_accounts AS
 SELECT person_id,active,coalesce(service,'unassigned') AS service,coalesce(requested_service,'none') AS requested_service FROM fulfillment.captains;
-- +goose StatementBegin
CREATE FUNCTION operators.set_captain_service_state(operator_subject uuid, target_person bigint, is_active boolean, next_service text, reject_request boolean) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; current_service text;
BEGIN
 SELECT o.person_id INTO actor FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
 WHERE l.provider_subject=operator_subject AND o.state='active' FOR SHARE OF l,o;
 IF NOT FOUND THEN RETURN -2; END IF;
 IF reject_request IS NULL OR (reject_request AND next_service IS NOT NULL) OR is_active IS NULL OR (next_service IS NOT NULL AND next_service NOT IN ('delivery','passenger')) THEN RETURN -3; END IF;
 PERFORM 1 FROM identity.people WHERE id=target_person FOR KEY SHARE;
 IF NOT FOUND THEN RETURN 0; END IF;
 PERFORM fulfillment.set_captain_admission(target_person,is_active);
 IF reject_request THEN
  PERFORM fulfillment.reject_captain_service_request(target_person,actor);
 END IF;
 IF next_service IS NOT NULL AND NOT fulfillment.change_captain_service(target_person,actor,next_service) THEN RAISE EXCEPTION 'Captain service cannot change while work is active' USING ERRCODE='40001'; END IF;
 SELECT service INTO current_service FROM fulfillment.captains WHERE person_id=target_person;
 IF is_active AND current_service IS NULL THEN RAISE EXCEPTION 'Captain service required' USING ERRCODE='40001'; END IF;
 RETURN target_person;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION operators.set_captain_service_state(operator_subject uuid, target_person bigint, is_active boolean, next_service text, reject_request boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION operators.set_captain_service_state(operator_subject uuid, target_person bigint, is_active boolean, next_service text, reject_request boolean) TO scope_runtime;
