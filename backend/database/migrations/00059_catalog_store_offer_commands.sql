-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.bump_stock_offer_revisions(target_stock uuid) RETURNS void
    LANGUAGE sql
    SET search_path TO 'pg_catalog'
    AS $$
    UPDATE catalog.store_items SET revision=revision+1 WHERE stock_id=target_stock;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.bump_stock_offer_revisions(target_stock uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.update_item(subject uuid, target_store bigint, target_item bigint, expected bigint, item_price bigint, item_currency text, item_available boolean) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 DECLARE current_item catalog.store_items%ROWTYPE;
 BEGIN
  IF expected IS NULL OR expected<1 OR item_price IS NULL OR item_price NOT BETWEEN 0 AND 9007199254740991
   OR item_currency IS NULL OR item_currency !~ '^[A-Z]{3}$' OR item_available IS NULL THEN RETURN -1; END IF;
  SELECT i.* INTO current_item FROM catalog.store_items i
   JOIN merchants.store_owners o ON o.store_id=i.store_id
   JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
   JOIN identity.identity_links l ON l.person_id=m.person_id
   JOIN identity.store_access_grants g ON g.store_id=i.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
   WHERE l.provider_subject=subject AND i.store_id=target_store AND i.id=target_item
   FOR UPDATE OF i FOR SHARE OF o,m,l,g;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF current_item.revision<>expected THEN
   IF current_item.revision=expected+1 AND
    (current_item.price_minor,current_item.currency,current_item.available)=(item_price,item_currency,item_available)
   THEN RETURN current_item.revision; END IF;
   RETURN -1;
  END IF;
  IF (current_item.price_minor,current_item.currency,current_item.available)=(item_price,item_currency,item_available)
  THEN RETURN current_item.revision; END IF;
  UPDATE catalog.store_items SET price_minor=item_price,currency=item_currency,available=item_available,
   revision=revision+1 WHERE id=target_item;
  RETURN expected+1;
 END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.update_item(subject uuid, target_store bigint, target_item bigint, expected bigint, item_price bigint, item_currency text, item_available boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.update_item(subject uuid, target_store bigint, target_item bigint, expected bigint, item_price bigint, item_currency text, item_available boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.advance_variable_offer_terms() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF (NEW.price_minor,NEW.currency,NEW.available,NEW.unit) IS DISTINCT FROM
    (OLD.price_minor,OLD.currency,OLD.available,OLD.unit) THEN
  UPDATE catalog.variable_offer_terms SET revision=revision+1 WHERE item_id=NEW.id;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.advance_variable_offer_terms() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.create_measured_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean, kind text, base_amount bigint, available_base bigint, rate_minor bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE merchant bigint; prior record; result jsonb; stock uuid; suffix text;
BEGIN
 IF kind IS NULL OR kind NOT IN ('mass','volume','length')
 OR base_amount IS NULL OR base_amount NOT BETWEEN 1 AND 9007199254740991
 OR available_base IS NULL OR available_base NOT BETWEEN 0 AND 9007199254740991
 OR rate_minor IS NULL OR rate_minor NOT BETWEEN 0 AND 9007199254740991
 THEN RETURN '400'::jsonb; END IF;
 suffix:=CASE kind WHEN 'mass' THEN 'غ' WHEN 'volume' THEN 'مل' ELSE 'مم' END;
 IF unit IS DISTINCT FROM ('عبوة '||base_amount::text||' '||suffix)
 OR available_base % base_amount<>0 OR available_base/base_amount>2147483647
 OR catalog.measured_price_minor(rate_minor,base_amount) IS NULL
 OR quantity IS DISTINCT FROM (available_base/base_amount)::bigint
 OR price IS DISTINCT FROM catalog.measured_price_minor(rate_minor,base_amount)
 THEN RETURN '400'::jsonb; END IF;
 -- Match the existing creator's lock order and authorization.
 SELECT m.id INTO merchant FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target_store FOR UPDATE OF m FOR SHARE OF o,l,g;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT i.stock_id,f.kind,f.base_amount INTO prior FROM catalog.store_items i
 LEFT JOIN inventory.fixed_sale_packs f ON f.stock_id=i.stock_id
 WHERE i.request_id=request_key AND i.store_id=target_store;
 IF FOUND AND (prior.kind IS DISTINCT FROM kind OR prior.base_amount IS DISTINCT FROM base_amount)
 THEN RETURN '409'::jsonb; END IF;
 result:=catalog.create_catalogue_offer(subject,target_store,variant,request_key,unit,price,currency,quantity,available);
 IF jsonb_typeof(result)='object' AND prior.stock_id IS NULL THEN
  SELECT stock_id INTO STRICT stock FROM catalog.store_items WHERE id=(result->>'itemId')::bigint AND store_id=target_store;
  PERFORM inventory.define_fixed_sale_pack(stock,kind,base_amount);
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.create_measured_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean, kind text, base_amount bigint, available_base bigint, rate_minor bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.create_measured_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean, kind text, base_amount bigint, available_base bigint, rate_minor bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.create_variable_sale_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, kind text, rate bigint, currency text, available_base integer, available boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE merchant bigint; prior uuid; prior_kind text; result jsonb; stock uuid;
BEGIN
 IF kind IS NULL OR kind NOT IN ('mass','volume','length') OR rate IS NULL OR rate NOT BETWEEN 0 AND 9007199254740991
  OR currency IS NULL OR currency !~ '^[A-Z]{3}$' OR available_base IS NULL OR available_base<0
  OR available IS NULL OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
 THEN RETURN '400'::jsonb; END IF;
 SELECT m.id INTO merchant FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target_store FOR UPDATE OF m FOR SHARE OF o,l,g;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT i.stock_id,v.kind INTO prior,prior_kind FROM catalog.store_items i
 LEFT JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
 WHERE i.request_id=request_key AND i.store_id=target_store;
 IF FOUND AND prior_kind IS DISTINCT FROM kind THEN RETURN '409'::jsonb; END IF;
 IF prior IS NULL AND NOT catalog.lock_variant_category(target_store,variant) THEN RETURN '409'::jsonb; END IF;
 result:=catalog.insert_catalogue_offer(subject,target_store,variant,request_key,
  inventory.measured_base_unit(kind),rate,currency,available_base,available);
 IF jsonb_typeof(result)='object' AND prior IS NULL THEN
  SELECT stock_id INTO STRICT stock FROM catalog.store_items
   WHERE id=(result->>'itemId')::bigint AND store_id=target_store;
  PERFORM inventory.define_variable_sale_unit(stock,kind);
  INSERT INTO catalog.variable_offer_terms(item_id) VALUES((result->>'itemId')::bigint);
 END IF;
 RETURN result;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.create_variable_sale_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, kind text, rate bigint, currency text, available_base integer, available boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.create_variable_sale_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, kind text, rate bigint, currency text, available_base integer, available boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.update_variable_sale_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected_revision bigint, kind text, rate bigint, currency text, available boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; s inventory.stock%ROWTYPE; i catalog.store_items%ROWTYPE;
 prior catalog.variable_offer_update_receipts%ROWTYPE; title text; result bigint; terms_revision bigint;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR expected_revision IS NULL OR expected_revision<1 OR kind IS NULL OR kind NOT IN ('mass','volume','length')
  OR rate IS NULL OR rate NOT BETWEEN 0 AND 9007199254740991 OR currency IS NULL OR currency !~ '^[A-Z]{3}$'
  OR available IS NULL THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.variable-update:'||request_key::text,0));
 SELECT m.person_id INTO actor FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target_store FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO prior FROM catalog.variable_offer_update_receipts WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.item_id,prior.expected_revision,prior.kind,prior.rate_minor,prior.currency,prior.available)
    IS DISTINCT FROM (actor,target_store,target_item,expected_revision,kind,rate,currency,available)
  THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_item,'revision',prior.result_revision::text);
 END IF;
 SELECT stock.* INTO s FROM inventory.stock stock JOIN catalog.store_items offer ON offer.stock_id=stock.id
 JOIN inventory.variable_sale_units v ON v.stock_id=stock.id AND v.kind=$6
 WHERE offer.store_id=target_store AND offer.id=target_item FOR UPDATE OF stock;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO STRICT i FROM catalog.store_items WHERE id=target_item AND store_id=target_store FOR UPDATE;
 SELECT revision INTO STRICT terms_revision FROM catalog.variable_offer_terms WHERE item_id=i.id;
 IF terms_revision<>expected_revision OR terms_revision=9223372036854775807
   OR i.revision=9223372036854775807 THEN RETURN '409'::jsonb; END IF;
 SELECT p.title INTO STRICT title FROM catalog.store_skus k
 JOIN catalog.variant_details p ON p.id=k.variant_id
 WHERE k.id=i.sku_id AND k.store_id=target_store;
 IF (i.price_minor,i.currency,i.available) IS NOT DISTINCT FROM (rate,currency,available) THEN
  result:=terms_revision;
 ELSE
  result:=catalog.update_item(subject,target_store,target_item,i.revision,rate,currency,available);
  IF result<=0 THEN RETURN '409'::jsonb; END IF;
  SELECT revision INTO STRICT result FROM catalog.variable_offer_terms WHERE item_id=i.id;
 END IF;
 INSERT INTO catalog.variable_offer_update_receipts VALUES
  (request_key,actor,target_store,target_item,expected_revision,kind,rate,currency,available,result);
 RETURN jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_item,'revision',result::text);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.update_variable_sale_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected_revision bigint, kind text, rate bigint, currency text, available boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.update_variable_sale_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected_revision bigint, kind text, rate bigint, currency text, available boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.preserve_offer_update_receipt() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    RAISE EXCEPTION 'Offer update receipt is immutable' USING ERRCODE='23514';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.preserve_offer_update_receipt() FROM PUBLIC;
