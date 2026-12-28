-- +goose Up
CREATE VIEW catalog.variant_details AS
 SELECT v.id,v.product_id,p.title||' · '||v.label AS title,p.scope_store_id
 FROM catalog.variants v JOIN catalog.products p ON p.id=v.product_id;

CREATE VIEW catalog.effective_sku_gtins AS
 SELECT k.id AS sku_id,k.store_id,v.gtin
 FROM catalog.store_skus k JOIN catalog.variants v ON v.id=k.variant_id
 WHERE v.gtin IS NOT NULL;

CREATE VIEW catalog.owner_items_all AS
 SELECT l.provider_subject,i.id,i.store_id,p.title,i.unit,i.price_minor,i.currency,
  s.available_qty AS stock_qty,i.available,i.revision,p.id AS variant_id
 FROM catalog.store_items i
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variant_details p ON p.id=k.variant_id
 JOIN inventory.stock s ON s.id=i.stock_id
 JOIN merchants.store_owners o ON o.store_id=i.store_id
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.store_id=i.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL;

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
    o.variant_id
   FROM (catalog.owner_items_all o
     JOIN catalog.store_items i ON ((i.id = o.id)))
  WHERE (NOT (EXISTS ( SELECT
           FROM inventory.variable_sale_units v
          WHERE (v.stock_id = i.stock_id))));
GRANT SELECT ON TABLE catalog.owner_items TO scope_runtime;
