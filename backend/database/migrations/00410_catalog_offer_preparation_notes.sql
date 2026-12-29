-- +goose Up
-- Preparation permission belongs to a Store Offer and is bound to its current identity.
CREATE TABLE catalog.offer_preparation_note_policies (
 item_id bigint NOT NULL REFERENCES catalog.store_items(id),
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 request_id uuid NOT NULL CHECK(request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
 identity_version text NOT NULL CHECK(identity_version ~ '^[a-f0-9]{64}$'),
 enabled boolean NOT NULL,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(item_id,revision), UNIQUE(actor_id,request_id)
);

-- +goose StatementBegin
CREATE FUNCTION catalog.preserve_offer_preparation_note_policy() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'Offer preparation permission history is immutable' USING ERRCODE='23514';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.preserve_offer_preparation_note_policy() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_offer_preparation_note(subject uuid,target_store bigint,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE v text; identity jsonb; r catalog.offer_preparation_note_policies%ROWTYPE;
BEGIN
 IF NOT catalog.bundle_owner(subject,target_store) THEN RETURN '404'::jsonb; END IF;
 SELECT catalog.allergen_identity_version(i.id),
  jsonb_build_object('productId',p.id,'variantId',vr.id,'title',p.title,'label',vr.label,'unit',i.unit)
 INTO v,identity FROM catalog.store_items i
 JOIN catalog.store_skus sku ON sku.id=i.sku_id AND sku.store_id=i.store_id
 JOIN catalog.variants vr ON vr.id=sku.variant_id JOIN catalog.products p ON p.id=vr.product_id
 WHERE i.id=target AND i.store_id=target_store;
 IF NOT FOUND OR v IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO r FROM catalog.offer_preparation_note_policies WHERE item_id=target ORDER BY revision DESC LIMIT 1;
 RETURN jsonb_build_object('storeId',target_store,'itemId',target,'identityVersion',v,
  'identity',identity,'revision',coalesce(r.revision,0),'enabled',coalesce(r.enabled AND r.identity_version=v,false),
  'stale',r.revision IS NOT NULL AND r.identity_version<>v);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_offer_preparation_note(subject uuid,target_store bigint,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_offer_preparation_note(subject uuid,target_store bigint,target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.save_offer_preparation_note(subject uuid,target_store bigint,target bigint,key uuid,expected bigint,version text,enabled boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r catalog.offer_preparation_note_policies%ROWTYPE; latest bigint; v text;
BEGIN
 IF NOT catalog.bundle_owner(subject,target_store) THEN RETURN '404'::jsonb; END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 OR key IS NULL
  OR key='00000000-0000-0000-0000-000000000000'::uuid OR expected IS NULL
  OR expected NOT BETWEEN 0 AND 9007199254740990 OR version IS NULL OR version !~ '^[a-f0-9]{64}$'
  OR enabled IS NULL THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.preparation.actor:'||actor::text||':'||key::text,0));
 SELECT * INTO r FROM catalog.offer_preparation_note_policies WHERE actor_id=actor AND request_id=key;
 IF FOUND THEN
  IF (r.store_id,r.item_id,r.revision,r.identity_version,r.enabled)
   IS DISTINCT FROM (target_store,target,expected+1,version,enabled) THEN RETURN '409'::jsonb; END IF;
 ELSE
  PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.preparation.item:'||target::text,0));
  IF NOT EXISTS(SELECT FROM catalog.store_items WHERE id=target AND store_id=target_store) THEN RETURN '404'::jsonb; END IF;
  IF NOT catalog.lock_allergen_identity(target) THEN RETURN '409'::jsonb; END IF;
  v:=catalog.allergen_identity_version(target);
  SELECT coalesce(max(revision),0) INTO latest FROM catalog.offer_preparation_note_policies WHERE item_id=target;
  IF v IS DISTINCT FROM version OR latest<>expected THEN RETURN '409'::jsonb; END IF;
  INSERT INTO catalog.offer_preparation_note_policies(item_id,store_id,revision,actor_id,request_id,identity_version,enabled)
  VALUES(target,target_store,expected+1,actor,key,version,enabled) RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('storeId',r.store_id,'itemId',r.item_id,'identityVersion',r.identity_version,
  'revision',r.revision,'enabled',r.enabled,'stale',false);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.save_offer_preparation_note(subject uuid,target_store bigint,target bigint,key uuid,expected bigint,version text,enabled boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.save_offer_preparation_note(subject uuid,target_store bigint,target bigint,key uuid,expected bigint,version text,enabled boolean) TO scope_runtime;

-- Only published, available Store Offers expose this capability.
-- +goose StatementBegin
CREATE FUNCTION catalog.offer_preparation_note_allowed(target_store bigint,target bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((
  SELECT p.enabled AND p.identity_version=catalog.allergen_identity_version(i.id)
  FROM catalog.store_items i JOIN merchants.published_stores s ON s.id=i.store_id
  JOIN LATERAL (SELECT * FROM catalog.offer_preparation_note_policies h
   WHERE h.item_id=i.id ORDER BY h.revision DESC LIMIT 1) p ON true
  WHERE i.store_id=target_store AND i.id=target AND i.available
 ),false);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.offer_preparation_note_allowed(target_store bigint,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.offer_preparation_note_allowed(target_store bigint,target bigint) TO scope_runtime;

-- Checkout holds the same offer-policy lock as the writer through the order commit.
-- Call after taking the canonical stock locks to retain the existing lock order.
-- +goose StatementBegin
CREATE FUNCTION catalog.lock_offer_preparation_note(target_store bigint,target bigint) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF target_store IS NULL OR target IS NULL THEN RETURN false; END IF;
 PERFORM pg_advisory_xact_lock_shared(hashtextextended('bthwani.preparation.item:'||target::text,0));
 IF NOT catalog.lock_allergen_identity(target) THEN RETURN false; END IF;
 RETURN catalog.offer_preparation_note_allowed(target_store,target);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.lock_offer_preparation_note(target_store bigint,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.lock_offer_preparation_note(target_store bigint,target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.lock_offer_preparation_note_version(target_store bigint,target bigint,version text) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF version IS NULL OR version !~ '^[a-f0-9]{64}$' THEN RETURN false; END IF;
 IF NOT catalog.lock_offer_preparation_note(target_store,target) THEN RETURN false; END IF;
 RETURN catalog.allergen_identity_version(target) IS NOT DISTINCT FROM version;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.lock_offer_preparation_note_version(target_store bigint,target bigint,version text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.lock_offer_preparation_note_version(target_store bigint,target bigint,version text) TO scope_runtime;

CREATE OR REPLACE VIEW catalog.public_store_items AS
 SELECT i.id,i.store_id,p.title,i.unit,i.price_minor,i.currency,
  greatest(q.central_qty,b.max_qty) AS stock_qty,q.central_qty AS central_stock_qty,
  jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
   'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
   'stockQty',greatest(q.central_qty,b.max_qty),'centralStockQty',q.central_qty,
   'pickupStock',coalesce(b.balances,'[]'::jsonb))
   || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.id),
      'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor)))
   || jsonb_strip_nulls(jsonb_build_object('purchaseLimit',i.purchase_limit,'orderingHours',i.ordering_hours,'orderingHoursOpen',catalog.offer_hours_open(i.ordering_hours),'preparationNoteAllowed',CASE WHEN catalog.offer_preparation_note_allowed(i.store_id,i.id) THEN true END,'preparationNoteIdentityVersion',CASE WHEN catalog.offer_preparation_note_allowed(i.store_id,i.id) THEN catalog.allergen_identity_version(i.id) END)) AS offer
 FROM merchants.published_stores store
 JOIN catalog.store_items i ON i.store_id=store.id AND i.available
  AND NOT EXISTS (SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id)
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variant_details p ON p.id=k.variant_id
 JOIN inventory.stock s ON s.id=i.stock_id
 CROSS JOIN LATERAL (SELECT inventory.saleable_lot_qty(s.id,s.available_qty) AS central_qty) q
 CROSS JOIN LATERAL (
  SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
   jsonb_agg(jsonb_build_object('branchId',located.branch_id,
    'stockQty',inventory.saleable_lot_qty(located.id,located.available_qty))
    ORDER BY located.branch_id) AS balances
  FROM inventory.stock located
  JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
  WHERE store.pickup_enabled AND located.parent_stock_id=s.id
   AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
 ) b
 WHERE greatest(q.central_qty,b.max_qty)>0;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_variable_offer(target_store bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('storeId',i.store_id,'itemId',i.id,'title',p.title,'kind',v.kind,
  'baseUnit',inventory.measured_base_unit(v.kind),'basisBase',v.basis_base,
  'rateMinor',i.price_minor,'currency',i.currency,'revision',terms.revision::text,
  'availableBase',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),
  'centralAvailableBase',inventory.saleable_lot_qty(s.id,s.available_qty),
  'pickupStock',coalesce(b.balances,'[]'::jsonb))
  || jsonb_strip_nulls(jsonb_build_object('purchaseLimit',i.purchase_limit,'orderingHours',i.ordering_hours,'orderingHoursOpen',catalog.offer_hours_open(i.ordering_hours),'preparationNoteAllowed',CASE WHEN catalog.offer_preparation_note_allowed(i.store_id,i.id) THEN true END,'preparationNoteIdentityVersion',CASE WHEN catalog.offer_preparation_note_allowed(i.store_id,i.id) THEN catalog.allergen_identity_version(i.id) END))
 FROM merchants.published_stores store
 JOIN catalog.store_items i ON i.store_id=store.id AND i.available
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variant_details p ON p.id=k.variant_id
 JOIN inventory.stock s ON s.id=i.stock_id
 JOIN inventory.variable_sale_units v ON v.stock_id=s.id
 JOIN catalog.variable_offer_terms terms ON terms.item_id=i.id
 CROSS JOIN LATERAL (
  SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
   jsonb_agg(jsonb_build_object('branchId',located.branch_id,
     'availableBase',inventory.saleable_lot_qty(located.id,located.available_qty)) ORDER BY located.branch_id) AS balances
  FROM inventory.stock located JOIN merchants.available_pickup_branches pub
   ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
  WHERE store.pickup_enabled AND located.parent_stock_id=s.id
   AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
 ) b
 WHERE store.id=target_store AND i.id=target_item
  AND greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty)>0;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_variable_offer(target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_variable_offer(target_store bigint, target_item bigint) TO scope_runtime;
