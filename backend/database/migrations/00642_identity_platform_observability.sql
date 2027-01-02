-- +goose Up
-- Platform technical access is independent of business and Developer grants.
CREATE TABLE identity.platform_observability_grants (
 person_id bigint PRIMARY KEY REFERENCES identity.people(id),
 granted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 revoked_at timestamptz
);
CREATE TABLE identity.platform_observability_reads (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 person_id bigint NOT NULL REFERENCES identity.people(id),
 read_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON TABLE identity.platform_observability_grants, identity.platform_observability_reads FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.authorize_platform_observability(subject uuid) RETURNS boolean
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint;
BEGIN
 SELECT l.person_id INTO person FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
 JOIN identity.platform_observability_grants g ON g.person_id=l.person_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject FOR SHARE OF l,o,g;
 IF NOT FOUND THEN RETURN false; END IF;
 INSERT INTO identity.platform_observability_reads(person_id) VALUES(person);
 RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.authorize_platform_observability(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.authorize_platform_observability(subject uuid) TO scope_runtime;
