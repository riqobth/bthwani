-- +goose Up
CREATE TABLE operators.operators (
    id bigint NOT NULL,
    person_id bigint NOT NULL,
    state text NOT NULL,
    CONSTRAINT operators_state_check CHECK ((state = ANY (ARRAY['active'::text, 'suspended'::text])))
);
GRANT SELECT ON TABLE operators.operators TO scope_runtime;
