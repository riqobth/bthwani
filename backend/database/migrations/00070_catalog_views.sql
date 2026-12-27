-- +goose Up
CREATE VIEW catalog.effective_products AS
 SELECT p.id,
    p.store_id,
    COALESCE(p.title, ((s.title || ' · '::text) || v.label)) AS title,
    p.shared_variant_id
   FROM ((catalog.products p
     LEFT JOIN catalog.shared_variants v ON ((v.id = p.shared_variant_id)))
     LEFT JOIN catalog.shared_products s ON ((s.id = v.product_id)));

CREATE VIEW catalog.effective_sku_gtins AS
 SELECT sku_gtins.sku_id,
    sku_gtins.store_id,
    sku_gtins.gtin
   FROM catalog.sku_gtins
UNION ALL
 SELECT k.id AS sku_id,
    k.store_id,
    sv.gtin
   FROM (((catalog.store_skus k
     JOIN catalog.variants v ON (((v.id = k.variant_id) AND (v.store_id = k.store_id))))
     JOIN catalog.products p ON (((p.id = v.product_id) AND (p.store_id = v.store_id))))
     JOIN catalog.shared_variants sv ON ((sv.id = p.shared_variant_id)))
  WHERE (sv.gtin IS NOT NULL);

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

CREATE VIEW catalog.owner_items AS
 SELECT o.provider_subject,
    o.id,
    o.store_id,
    o.title,
    o.unit,
    o.price_minor,
    o.currency,
    o.stock_qty,
    o.available,
    o.revision,
    o.shared_variant_id
   FROM (catalog.owner_items_all o
     JOIN catalog.store_items i ON ((i.id = o.id)))
  WHERE (NOT (EXISTS ( SELECT
           FROM inventory.variable_sale_units v
          WHERE (v.stock_id = i.stock_id))));
GRANT SELECT ON TABLE catalog.owner_items TO scope_runtime;

CREATE VIEW catalog.public_store_items_all AS
 SELECT i.id,
    i.store_id,
    p.title,
    i.unit,
    i.price_minor,
    i.currency,
    (((s.available_qty)::numeric - COALESCE(( SELECT sum((b.quantity)::bigint) AS sum
           FROM (inventory.stock_lot_balances b
             JOIN inventory.stock_lots l ON ((l.id = b.lot_id)))
          WHERE ((b.stock_id = s.id) AND (l.expires_on < (timezone('Asia/Aden'::text, statement_timestamp()))::date))), (0)::numeric)))::integer AS stock_qty
   FROM (((((((catalog.store_items i
     JOIN catalog.store_skus k ON (((k.id = i.sku_id) AND (k.store_id = i.store_id))))
     JOIN catalog.variants v ON (((v.id = k.variant_id) AND (v.store_id = k.store_id))))
     JOIN catalog.effective_products p ON (((p.id = v.product_id) AND (p.store_id = v.store_id))))
     JOIN inventory.stock s ON ((s.id = i.stock_id)))
     JOIN merchants.store_drafts d ON (((d.store_id = i.store_id) AND (d.stage = 'published'::text))))
     JOIN merchants.store_owners o ON ((o.store_id = i.store_id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
  WHERE ((i.available = true) AND ((((s.available_qty)::numeric - COALESCE(( SELECT sum((b.quantity)::bigint) AS sum
           FROM (inventory.stock_lot_balances b
             JOIN inventory.stock_lots l ON ((l.id = b.lot_id)))
          WHERE ((b.stock_id = s.id) AND (l.expires_on < (timezone('Asia/Aden'::text, statement_timestamp()))::date))), (0)::numeric)))::integer > 0));

CREATE VIEW catalog.public_store_items AS
 SELECT o.id,
    o.store_id,
    o.title,
    o.unit,
    o.price_minor,
    o.currency,
    o.stock_qty
   FROM (catalog.public_store_items_all o
     JOIN catalog.store_items i ON ((i.id = o.id)))
  WHERE (NOT (EXISTS ( SELECT
           FROM inventory.variable_sale_units v
          WHERE (v.stock_id = i.stock_id))));
GRANT SELECT ON TABLE catalog.public_store_items TO scope_runtime;
