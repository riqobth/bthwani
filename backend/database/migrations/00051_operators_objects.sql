-- +goose Up
CREATE VIEW operators.captain_accounts AS
 SELECT person_id,
    active
   FROM fulfillment.captains;

CREATE VIEW operators.merchant_accounts AS
 SELECT id,
    person_id,
    state
   FROM merchants.merchants;

CREATE VIEW operators.reviewable_stores AS
 SELECT s.id,
    s.name,
    d.city,
    d.address,
    COALESCE(c.name_ar, ''::text) AS activity,
    d.stage,
    d.revision,
    d.review_note,
    d.category_id
   FROM ((((merchants.store_drafts d
     JOIN merchants.stores s ON ((s.id = d.store_id)))
     JOIN merchants.store_owners o ON ((o.store_id = s.id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
     LEFT JOIN merchants.discovery_categories c ON ((c.id = d.category_id)));

CREATE VIEW operators.submitted_stores AS
 SELECT s.id,
    s.name,
    d.city,
    d.address,
    COALESCE(c.name_ar, ''::text) AS activity,
    d.stage,
    d.revision,
    d.review_note,
    d.category_id
   FROM ((((merchants.store_drafts d
     JOIN merchants.stores s ON ((s.id = d.store_id)))
     JOIN merchants.store_owners o ON ((o.store_id = s.id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
     LEFT JOIN merchants.discovery_categories c ON ((c.id = d.category_id)))
  WHERE (d.stage = 'submitted'::text);

ALTER TABLE promotions.campaigns ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME promotions.campaigns_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE promotions.coupons ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME promotions.coupons_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
