-- +goose Up
CREATE OR REPLACE VIEW operators.reviewable_stores AS
 SELECT s.id,
    s.name,
    d.city,
    d.address,
    COALESCE(c.name_ar, ''::text) AS activity,
    d.stage,
    d.revision,
    d.review_note,
    d.category_id,
    d.draft_latitude, d.draft_longitude, d.publish_location
   FROM ((((merchants.store_drafts d
     JOIN merchants.stores s ON ((s.id = d.store_id)))
     JOIN merchants.store_owners o ON ((o.store_id = s.id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
     LEFT JOIN merchants.discovery_categories c ON ((c.id = d.category_id)));

CREATE OR REPLACE VIEW operators.submitted_stores AS
 SELECT s.id,
    s.name,
    d.city,
    d.address,
    COALESCE(c.name_ar, ''::text) AS activity,
    d.stage,
    d.revision,
    d.review_note,
    d.category_id,
    d.draft_latitude, d.draft_longitude, d.publish_location
   FROM ((((merchants.store_drafts d
     JOIN merchants.stores s ON ((s.id = d.store_id)))
     JOIN merchants.store_owners o ON ((o.store_id = s.id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
     LEFT JOIN merchants.discovery_categories c ON ((c.id = d.category_id)))
  WHERE (d.stage = 'submitted'::text);
