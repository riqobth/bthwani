-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION support.ride_case_by_request(subject uuid,key uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; c support.cases%ROWTYPE;
BEGIN
 actor:=support.actor(subject,false);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO c FROM support.cases WHERE customer_id=actor AND request_id=key AND ride_id IS NOT NULL;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 RETURN support.case_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.ride_case_by_request(subject uuid,key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION support.ride_case_by_request(subject uuid,key uuid) TO scope_runtime;
