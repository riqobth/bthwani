-- +goose Up
ALTER TABLE catalog.store_items ADD CONSTRAINT store_item_recipe_scope UNIQUE(id,store_id);
CREATE TABLE catalog.bundle_recipes (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 store_id bigint NOT NULL REFERENCES merchants.store_owners(store_id),
 request_id uuid NOT NULL CHECK(request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
 name text NOT NULL CHECK(char_length(name) BETWEEN 1 AND 120 AND name=btrim(name) AND name !~ '[[:cntrl:]]'),
 UNIQUE(store_id,request_id), UNIQUE(id,store_id)
);
CREATE TABLE catalog.bundle_recipe_components (
 recipe_id uuid NOT NULL, store_id bigint NOT NULL, item_id bigint NOT NULL,
 quantity integer NOT NULL CHECK(quantity BETWEEN 1 AND 10000),
 PRIMARY KEY(recipe_id,item_id),
 FOREIGN KEY(recipe_id,store_id) REFERENCES catalog.bundle_recipes(id,store_id),
 FOREIGN KEY(item_id,store_id) REFERENCES catalog.store_items(id,store_id)
);
REVOKE ALL ON catalog.bundle_recipes,catalog.bundle_recipe_components FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.bundle_owner(subject uuid,target_store bigint) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION catalog.bundle_owner(uuid,bigint) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.bundle_recipe_json(target uuid) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',r.id,'storeId',r.store_id,'requestId',r.request_id,'name',r.name,
  'components',coalesce((SELECT jsonb_agg(jsonb_build_object('itemId',c.item_id,'quantity',c.quantity) ORDER BY c.item_id)
  FROM catalog.bundle_recipe_components c WHERE c.recipe_id=r.id),'[]'::jsonb))
 FROM catalog.bundle_recipes r WHERE r.id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.bundle_recipe_json(uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.save_bundle_recipe(subject uuid,target_store bigint,request_key uuid,recipe_name text,
 items bigint[],units integer[]) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.list_bundle_recipes(subject uuid,target_store bigint,after_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT catalog.bundle_owner(subject,target_store) THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(catalog.bundle_recipe_json(r.id) ORDER BY r.id)
  FROM (SELECT id FROM catalog.bundle_recipes WHERE store_id=target_store AND (after_id IS NULL OR id>after_id)
   ORDER BY id LIMIT 50) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.save_bundle_recipe(uuid,bigint,uuid,text,bigint[],integer[]),
 catalog.list_bundle_recipes(uuid,bigint,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.save_bundle_recipe(uuid,bigint,uuid,text,bigint[],integer[]),
 catalog.list_bundle_recipes(uuid,bigint,uuid) TO scope_runtime;
-- +goose Down
-- Forward recovery preserves saved recipes.
