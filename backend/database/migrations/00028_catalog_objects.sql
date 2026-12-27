-- +goose Up
CREATE VIEW catalog.owner_items_all AS
 SELECT l.provider_subject,
    i.id,
    i.store_id,
    p.title,
    i.unit,
    i.price_minor,
    i.currency,
    s.available_qty AS stock_qty,
    i.available,
    i.revision,
    p.shared_variant_id
   FROM ((((((((catalog.store_items i
     JOIN catalog.store_skus k ON (((k.id = i.sku_id) AND (k.store_id = i.store_id))))
     JOIN catalog.variants v ON (((v.id = k.variant_id) AND (v.store_id = k.store_id))))
     JOIN catalog.effective_products p ON (((p.id = v.product_id) AND (p.store_id = v.store_id))))
     JOIN inventory.stock s ON ((s.id = i.stock_id)))
     JOIN merchants.store_owners o ON ((o.store_id = i.store_id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
     JOIN identity.identity_links l ON ((l.person_id = m.person_id)))
     JOIN identity.store_access_grants g ON (((g.store_id = i.store_id) AND (g.person_id = m.person_id) AND (g.revoked_at IS NULL))));
