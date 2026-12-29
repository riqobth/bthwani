-- +goose Up
-- Match Unicode whitespace trimmed by the clients. PostgreSQL char_length counts code points.
-- +goose StatementBegin
CREATE FUNCTION merchants.trim_store_suspension_reason(value text) RETURNS text
 LANGUAGE sql IMMUTABLE STRICT SET search_path TO 'pg_catalog' AS $$
 SELECT btrim(value,chr(9)||chr(10)||chr(11)||chr(12)||chr(13)||chr(32)||chr(160)||chr(5760)||
  chr(8192)||chr(8193)||chr(8194)||chr(8195)||chr(8196)||chr(8197)||chr(8198)||chr(8199)||
  chr(8200)||chr(8201)||chr(8202)||chr(8232)||chr(8233)||chr(8239)||chr(8287)||chr(12288)||chr(65279));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.trim_store_suspension_reason(value text) FROM PUBLIC;
CREATE TABLE merchants.store_suspension_decisions (
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 request_id uuid NOT NULL UNIQUE CHECK(request_id <> '00000000-0000-0000-0000-000000000000'::uuid),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 state text NOT NULL CHECK(state IN ('active','suspended')),
 reason text NOT NULL CHECK(char_length(reason) BETWEEN 1 AND 500 AND reason=merchants.trim_store_suspension_reason(reason) AND reason !~ '[[:cntrl:]]'),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(store_id,revision)
);
