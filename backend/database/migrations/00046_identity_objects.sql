-- +goose Up
CREATE VIEW identity.account_profiles AS
 SELECT l.provider_subject,
    l.person_id,
    COALESCE(m.state, 'none'::text) AS merchant_state,
        CASE
            WHEN (c.person_id IS NULL) THEN 'none'::text
            WHEN c.active THEN 'active'::text
            WHEN c.application_pending THEN 'pending'::text
            ELSE 'inactive'::text
        END AS captain_state,
    (EXISTS ( SELECT 1
           FROM operators.operators o
          WHERE ((o.person_id = l.person_id) AND (o.state = 'active'::text)))) AS is_operator
   FROM ((identity.identity_links l
     LEFT JOIN merchants.merchants m ON ((m.person_id = l.person_id)))
     LEFT JOIN fulfillment.captains c ON ((c.person_id = l.person_id)));

CREATE TABLE identity.people (
    id bigint NOT NULL
);

CREATE SEQUENCE identity.person_id_seq
    START WITH 10000
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

CREATE TABLE identity.retired_subjects (
    provider_subject uuid NOT NULL,
    retired_at timestamp with time zone DEFAULT now() NOT NULL
);
