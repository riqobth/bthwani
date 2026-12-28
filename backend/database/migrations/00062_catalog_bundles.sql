-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.bundle_owner(subject uuid, target_store bigint) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM m.id FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g;
 RETURN FOUND;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.bundle_owner(subject uuid, target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.bundle_publication(subject uuid, target_store bigint, recipe uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT catalog.bundle_owner(subject,target_store) OR NOT EXISTS
 (SELECT FROM catalog.bundle_recipes WHERE id=recipe AND store_id=target_store) THEN RETURN '404'::jsonb; END IF;
 RETURN (SELECT jsonb_build_object('recipeId',recipe,'published',coalesce(p.published,false),'revision',coalesce(p.revision,0))
 FROM catalog.bundle_recipes r LEFT JOIN catalog.bundle_publications p ON p.recipe_id=r.id WHERE r.id=recipe);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.bundle_publication(subject uuid, target_store bigint, recipe uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.bundle_publication(subject uuid, target_store bigint, recipe uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.bundle_recipe_json(target uuid) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',r.id,'storeId',r.store_id,'requestId',r.request_id,'name',r.name,
  'components',coalesce((SELECT jsonb_agg(jsonb_build_object('itemId',c.item_id,'quantity',c.quantity) ORDER BY c.item_id)
  FROM catalog.bundle_recipe_components c WHERE c.recipe_id=r.id),'[]'::jsonb))
 FROM catalog.bundle_recipes r WHERE r.id=target;
$$;


SET default_tablespace = '';

SET default_table_access_method = heap;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.bundle_recipe_json(target uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.list_bundle_recipes(subject uuid, target_store bigint, after_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT catalog.bundle_owner(subject,target_store) THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(catalog.bundle_recipe_json(r.id) ORDER BY r.id)
  FROM (SELECT id FROM catalog.bundle_recipes WHERE store_id=target_store AND (after_id IS NULL OR id>after_id)
   ORDER BY id LIMIT 50) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.list_bundle_recipes(subject uuid, target_store bigint, after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.list_bundle_recipes(subject uuid, target_store bigint, after_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_bundle_recipe(target uuid, target_store bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; capacity bigint; n integer; currencies integer; total numeric;
BEGIN
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN RETURN NULL; END IF;
 IF NOT EXISTS(SELECT FROM catalog.bundle_recipes r JOIN catalog.bundle_publications b ON b.recipe_id=r.id
  WHERE r.id=target AND r.store_id=target_store AND b.published) THEN RETURN NULL; END IF;
 WITH lines AS MATERIALIZED (
  SELECT c.quantity,i.id,i.store_id,i.unit,i.price_minor,i.currency,p.title,i.stock_id,
   greatest(0,inventory.saleable_lot_qty(s.id,s.available_qty)) AS saleable
  FROM catalog.bundle_recipe_components c
  JOIN catalog.store_items i ON i.id=c.item_id AND i.store_id=c.store_id AND i.available
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
  JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
  JOIN inventory.stock s ON s.id=i.stock_id
  WHERE c.recipe_id=target AND c.store_id=target_store
 ), demands AS (
  SELECT stock_id,sum(quantity::bigint) demand,min(saleable) saleable FROM lines GROUP BY stock_id
 )
 SELECT (SELECT min(floor(saleable::numeric/demand))::bigint FROM demands),count(*)::integer,count(DISTINCT currency)::integer,
  sum(price_minor::numeric*quantity),jsonb_agg(jsonb_build_object('quantity',quantity,'offer',
   jsonb_build_object('id',id,'storeId',store_id,'title',title,'unit',unit,'priceMinor',price_minor,
    'currency',currency,'stockQty',saleable)) ORDER BY id)
 INTO capacity,n,currencies,total,result FROM lines;
 IF capacity IS NULL OR capacity<1 OR n<>(SELECT count(*) FROM catalog.bundle_recipe_components WHERE recipe_id=target)
 OR currencies<>1 OR total>9007199254740991 THEN RETURN NULL; END IF;
 RETURN jsonb_build_object('id',target,'name',(SELECT name FROM catalog.bundle_recipes WHERE id=target),
  'components',result,'maxBundles',capacity);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_bundle_recipe(target uuid, target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_bundle_recipes(target_store bigint, after_id uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(page.value ORDER BY page.id),'[]'::jsonb) FROM (
  SELECT r.id,catalog.public_bundle_recipe(r.id,target_store) AS value
  FROM catalog.bundle_recipes r JOIN catalog.bundle_publications b ON b.recipe_id=r.id AND b.published
  WHERE r.store_id=target_store AND (after_id IS NULL OR r.id>after_id)
   AND catalog.public_bundle_recipe(r.id,target_store) IS NOT NULL
  ORDER BY r.id LIMIT 24
 ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_bundle_recipes(target_store bigint, after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_bundle_recipes(target_store bigint, after_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.save_bundle_recipe(subject uuid, target_store bigint, request_key uuid, recipe_name text, items bigint[], units integer[]) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF EXISTS(SELECT FROM unnest(items) x WHERE inventory.is_variable_offer(target_store,x)) THEN RETURN '404'::jsonb; END IF;
DECLARE prior catalog.bundle_recipes%ROWTYPE; result uuid; matched integer;
BEGIN
 IF NOT catalog.bundle_owner(subject,target_store) THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
 OR recipe_name IS NULL OR char_length(recipe_name) NOT BETWEEN 1 AND 120 OR recipe_name<>btrim(recipe_name)
 OR recipe_name ~ '[[:cntrl:]]' OR items IS NULL OR units IS NULL OR cardinality(items) NOT BETWEEN 1 AND 50
 OR cardinality(items)<>cardinality(units) OR (SELECT count(DISTINCT id) FROM unnest(items) id)<>cardinality(items)
 OR EXISTS(SELECT FROM unnest(items,units) r(id,qty)
  WHERE id IS NULL OR id NOT BETWEEN 1 AND 9007199254740991 OR qty IS NULL OR qty NOT BETWEEN 1 AND 10000)
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.bundle:'||target_store::text||':'||request_key::text,0));
 SELECT * INTO prior FROM catalog.bundle_recipes WHERE store_id=target_store AND request_id=request_key;
 IF FOUND THEN
  IF prior.name<>recipe_name OR EXISTS(
   SELECT FROM (SELECT item_id,quantity FROM catalog.bundle_recipe_components WHERE recipe_id=prior.id) a
   FULL JOIN unnest(items,units) b(id,qty) ON a.item_id=b.id AND a.quantity=b.qty
   WHERE a.item_id IS NULL OR b.id IS NULL)
  THEN RETURN '409'::jsonb; END IF;
  RETURN catalog.bundle_recipe_json(prior.id);
 END IF;
 PERFORM i.id FROM catalog.store_items i WHERE i.store_id=target_store AND i.id=ANY(items)
 ORDER BY i.id FOR SHARE;
 SELECT count(*)::integer INTO matched FROM catalog.store_items
 WHERE store_id=target_store AND id=ANY(items) AND available;
 IF matched<>cardinality(items) THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.bundle_recipes(store_id,request_id,name) VALUES(target_store,request_key,recipe_name) RETURNING id INTO result;
 INSERT INTO catalog.bundle_recipe_components(recipe_id,store_id,item_id,quantity)
 SELECT result,target_store,id,qty FROM unnest(items,units) r(id,qty);
 RETURN catalog.bundle_recipe_json(result);
END;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.save_bundle_recipe(subject uuid, target_store bigint, request_key uuid, recipe_name text, items bigint[], units integer[]) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.save_bundle_recipe(subject uuid, target_store bigint, request_key uuid, recipe_name text, items bigint[], units integer[]) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.set_bundle_publication(subject uuid, target_store bigint, recipe uuid, request_key uuid, expected integer, desired boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE prior catalog.bundle_publication_commands%ROWTYPE; current_revision integer; current_state boolean;
BEGIN
 IF NOT catalog.bundle_owner(subject,target_store) THEN RETURN '404'::jsonb; END IF;
 IF recipe IS NULL OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
 OR expected IS NULL OR expected NOT BETWEEN 0 AND 2147483646 OR desired IS NULL THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.bundle-publication:'||target_store::text||':'||request_key::text,0));
 SELECT * INTO prior FROM catalog.bundle_publication_commands WHERE store_id=target_store AND request_id=request_key;
 IF FOUND THEN
  IF (prior.recipe_id,prior.expected_revision,prior.published) IS DISTINCT FROM (recipe,expected,desired) THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('recipeId',recipe,'requestId',request_key,'published',desired,'revision',prior.resulting_revision);
 END IF;
 PERFORM id FROM catalog.bundle_recipes WHERE id=recipe AND store_id=target_store FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT published,revision INTO current_state,current_revision FROM catalog.bundle_publications WHERE recipe_id=recipe;
 current_state:=coalesce(current_state,false); current_revision:=coalesce(current_revision,0);
 IF current_revision<>expected OR current_state=desired THEN RETURN '409'::jsonb; END IF;
 IF desired AND EXISTS(
  SELECT FROM catalog.bundle_recipe_components c JOIN catalog.store_items i ON i.id=c.item_id AND i.store_id=c.store_id
  WHERE c.recipe_id=recipe AND NOT i.available
 ) THEN RETURN '409'::jsonb; END IF;
 IF desired AND (SELECT count(DISTINCT i.currency) FROM catalog.bundle_recipe_components c
  JOIN catalog.store_items i ON i.id=c.item_id WHERE c.recipe_id=recipe)<>1 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.bundle_publications(recipe_id,store_id,published,revision) VALUES(recipe,target_store,desired,expected+1)
 ON CONFLICT(recipe_id) DO UPDATE SET published=excluded.published,revision=excluded.revision;
 INSERT INTO catalog.bundle_publication_commands VALUES(target_store,request_key,recipe,expected,desired,expected+1);
 RETURN jsonb_build_object('recipeId',recipe,'requestId',request_key,'published',desired,'revision',expected+1);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.set_bundle_publication(subject uuid, target_store bigint, recipe uuid, request_key uuid, expected integer, desired boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.set_bundle_publication(subject uuid, target_store bigint, recipe uuid, request_key uuid, expected integer, desired boolean) TO scope_runtime;
