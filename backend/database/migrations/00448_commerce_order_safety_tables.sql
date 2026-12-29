-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION commerce.valid_order_safety_reason(value text) RETURNS boolean
 LANGUAGE sql IMMUTABLE STRICT SET search_path TO 'pg_catalog' AS $$
 SELECT char_length(value) BETWEEN 1 AND 1000 AND value=btrim(value,
  chr(9)||chr(10)||chr(11)||chr(12)||chr(13)||chr(32)||chr(160)||chr(5760)||
  chr(8192)||chr(8193)||chr(8194)||chr(8195)||chr(8196)||chr(8197)||chr(8198)||chr(8199)||
  chr(8200)||chr(8201)||chr(8202)||chr(8232)||chr(8233)||chr(8239)||chr(8287)||chr(12288)||chr(65279))
  AND value !~ '[[:cntrl:]]' AND position(chr(65533) IN value)=0;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.valid_order_safety_reason(value text) FROM PUBLIC;
CREATE TABLE commerce.order_safety_commands (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 order_id bigint NOT NULL REFERENCES commerce.orders(id),
 version bigint NOT NULL CHECK(version BETWEEN 1 AND 9007199254740991),
 request_id uuid NOT NULL UNIQUE CHECK(request_id<>'00000000-0000-0000-0000-000000000000'),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 action text NOT NULL CHECK(action IN ('hold','release')),
 reason text NOT NULL CHECK(commerce.valid_order_safety_reason(reason)),
 order_revision bigint NOT NULL CHECK(order_revision BETWEEN 1 AND 9007199254740991),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(order_id,version)
);
