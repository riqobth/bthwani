-- +goose Up
ALTER TABLE catalog.store_items ADD COLUMN allergen_identity_epoch bigint NOT NULL DEFAULT 1
 CHECK (allergen_identity_epoch BETWEEN 1 AND 9007199254740991);
CREATE TABLE catalog.offer_allergen_declarations (
 item_id bigint NOT NULL REFERENCES catalog.store_items(id),
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 revision bigint NOT NULL CHECK (revision BETWEEN 1 AND 9007199254740991),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 request_id uuid NOT NULL CHECK (request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
 identity_version text NOT NULL CHECK (identity_version ~ '^[a-f0-9]{64}$'),
 declaration jsonb,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(item_id,revision), UNIQUE(actor_id,request_id)
);

-- +goose StatementBegin
CREATE FUNCTION catalog.valid_allergen_declaration(value jsonb) RETURNS boolean
 LANGUAGE plpgsql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
DECLARE name text; seen text[]:=ARRAY[]::text[]; entry jsonb;
BEGIN
 IF value IS NULL THEN RETURN true; END IF;
 IF jsonb_typeof(value) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
 IF (SELECT count(*) FROM jsonb_object_keys(value))<>2
  OR jsonb_typeof(value->'contains') IS DISTINCT FROM 'array'
  OR jsonb_typeof(value->'mayContain') IS DISTINCT FROM 'array'
 THEN RETURN false; END IF;
 IF jsonb_array_length(value->'contains')+jsonb_array_length(value->'mayContain') NOT BETWEEN 1 AND 20
 THEN RETURN false; END IF;
 FOR entry IN SELECT x FROM jsonb_array_elements((value->'contains')||(value->'mayContain')) x LOOP
  IF jsonb_typeof(entry)<>'string' THEN RETURN false; END IF;
  name:=entry#>>'{}';
  IF char_length(name) NOT BETWEEN 1 AND 80
   OR name<>btrim(name,U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000')
   OR name ~ '[[:cntrl:]]' OR strpos(name,chr(65533))>0
   OR EXISTS(SELECT FROM generate_series(127,159) n WHERE strpos(name,chr(n))>0)
   OR lower(name)=ANY(seen) THEN RETURN false; END IF;
  seen:=array_append(seen,lower(name));
 END LOOP;
 RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.valid_allergen_declaration(value jsonb) FROM PUBLIC;

ALTER TABLE catalog.offer_allergen_declarations ADD CONSTRAINT offer_allergen_declaration_check
 CHECK (catalog.valid_allergen_declaration(declaration));

-- +goose StatementBegin
CREATE FUNCTION catalog.allergen_identity_version(target bigint) RETURNS text
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT encode(sha256(convert_to(jsonb_build_object('item',i.id,'store',i.store_id,'sku',i.sku_id,
  'stock',i.stock_id,'unit',i.unit,'product',p.id,'variant',v.id,'revision',p.revision,
  'epoch',i.allergen_identity_epoch)::text,'UTF8')),'hex')
 FROM catalog.store_items i JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id JOIN catalog.products p ON p.id=v.product_id WHERE i.id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.allergen_identity_version(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.lock_allergen_identity(target bigint) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 PERFORM i.id FROM catalog.store_items i JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id JOIN catalog.products p ON p.id=v.product_id
 WHERE i.id=target FOR SHARE OF p,v,k,i NOWAIT;
 RETURN FOUND;
EXCEPTION WHEN lock_not_available THEN RETURN false;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.lock_allergen_identity(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_offer_allergens(subject uuid,target_store bigint,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 -- The existing Store-owner lock also protects grant revocation.
 IF NOT catalog.bundle_owner(subject,target_store) THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('storeId',i.store_id,'itemId',i.id,'identityVersion',v.version,
  'identity',jsonb_build_object('productId',p.id,'variantId',vr.id,'title',p.title,'label',vr.label,'unit',i.unit),
  'revision',coalesce(d.revision,0),'declaration',d.declaration,
  'stale',d.declaration IS NOT NULL AND d.identity_version IS DISTINCT FROM v.version) INTO result
 FROM catalog.store_items i JOIN catalog.store_skus sku ON sku.id=i.sku_id AND sku.store_id=i.store_id
 JOIN catalog.variants vr ON vr.id=sku.variant_id JOIN catalog.products p ON p.id=vr.product_id
 CROSS JOIN LATERAL (SELECT catalog.allergen_identity_version(i.id) AS version) v
 LEFT JOIN LATERAL (
  SELECT a.* FROM catalog.offer_allergen_declarations a WHERE a.item_id=i.id ORDER BY a.revision DESC LIMIT 1
 ) d ON true WHERE i.id=target AND i.store_id=target_store;
 RETURN coalesce(result,'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_offer_allergens(subject uuid,target_store bigint,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_offer_allergens(subject uuid,target_store bigint,target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.save_offer_allergens(subject uuid,target_store bigint,target bigint,key uuid,expected bigint,version text,value jsonb) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r catalog.offer_allergen_declarations%ROWTYPE; latest bigint; current_version text;
BEGIN
 IF NOT catalog.bundle_owner(subject,target_store) THEN RETURN '404'::jsonb; END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 OR key IS NULL
  OR key='00000000-0000-0000-0000-000000000000'::uuid OR expected IS NULL OR expected NOT BETWEEN 0 AND 9007199254740990
  OR version IS NULL OR version !~ '^[a-f0-9]{64}$' OR NOT catalog.valid_allergen_declaration(value)
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.allergens.actor:'||actor::text||':'||key::text,0));
 SELECT * INTO r FROM catalog.offer_allergen_declarations WHERE actor_id=actor AND request_id=key;
 IF FOUND THEN
  IF r.store_id<>target_store OR r.item_id<>target OR r.revision<>expected+1 OR r.identity_version<>version
   OR r.declaration IS DISTINCT FROM value THEN RETURN '409'::jsonb; END IF;
 ELSE
  PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.allergens.item:'||target::text,0));
  IF NOT EXISTS(SELECT FROM catalog.store_items WHERE id=target AND store_id=target_store) THEN RETURN '404'::jsonb; END IF;
  IF NOT catalog.lock_allergen_identity(target) THEN RETURN '409'::jsonb; END IF;
  current_version:=catalog.allergen_identity_version(target);
  SELECT coalesce(max(revision),0) INTO latest FROM catalog.offer_allergen_declarations WHERE item_id=target;
  IF current_version IS DISTINCT FROM version OR latest<>expected THEN RETURN '409'::jsonb; END IF;
  INSERT INTO catalog.offer_allergen_declarations(item_id,store_id,revision,actor_id,request_id,identity_version,declaration)
  VALUES(target,target_store,expected+1,actor,key,version,value) RETURNING * INTO r;
 END IF;
 RETURN jsonb_build_object('storeId',r.store_id,'itemId',r.item_id,'identityVersion',r.identity_version,
  'revision',r.revision,'declaration',r.declaration);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.save_offer_allergens(subject uuid,target_store bigint,target bigint,key uuid,expected bigint,version text,value jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.save_offer_allergens(subject uuid,target_store bigint,target bigint,key uuid,expected bigint,version text,value jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_offer_allergens(target_store bigint,target bigint) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE value jsonb; version text; offer jsonb; kind text; display_identity jsonb;
BEGIN
 SELECT i.offer INTO offer FROM catalog.public_store_items i WHERE i.id=target AND i.store_id=target_store;
 IF FOUND THEN
  kind:='fixed';
  -- Match the identity fields returned by the related-offer projection.
  SELECT jsonb_strip_nulls(jsonb_build_object('productTitle',p.title,'optionLabel',v.label))
   INTO display_identity
  FROM catalog.store_items i JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
   JOIN catalog.variants v ON v.id=k.variant_id JOIN catalog.products p ON p.id=v.product_id
  WHERE i.id=target AND i.store_id=target_store;
  offer:=offer||coalesce(display_identity,'{}'::jsonb);
  IF target=ANY(catalog.public_offer_option_ids(target_store,ARRAY[target])) THEN
   offer:=offer||jsonb_build_object('hasOptions',true);
  END IF;
 ELSE
  offer:=catalog.public_variable_offer(target_store,target);
  IF offer IS NULL THEN RETURN '404'::jsonb; END IF;
  kind:='measured';
 END IF;
 version:=catalog.allergen_identity_version(target);
 SELECT declaration INTO value FROM catalog.offer_allergen_declarations
 WHERE item_id=target AND identity_version=version
  AND revision=(SELECT max(revision) FROM catalog.offer_allergen_declarations WHERE item_id=target);
 RETURN jsonb_build_object('kind',kind,'offer',offer,'declaration',value);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_offer_allergens(target_store bigint,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_offer_allergens(target_store bigint,target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.preserve_offer_allergens() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'Allergen declarations are immutable' USING ERRCODE='23514';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.preserve_offer_allergens() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.advance_allergen_offer_identity() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF (NEW.store_id,NEW.sku_id,NEW.stock_id,NEW.unit) IS DISTINCT FROM
  (OLD.store_id,OLD.sku_id,OLD.stock_id,OLD.unit) THEN
  NEW.allergen_identity_epoch:=OLD.allergen_identity_epoch+1;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.advance_allergen_offer_identity() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.advance_allergen_sku_identity() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF (NEW.store_id,NEW.variant_id) IS DISTINCT FROM (OLD.store_id,OLD.variant_id) THEN
  UPDATE catalog.store_items SET allergen_identity_epoch=allergen_identity_epoch+1 WHERE sku_id=NEW.id;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.advance_allergen_sku_identity() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.advance_allergen_variant_identity() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.product_id IS DISTINCT FROM OLD.product_id THEN
  UPDATE catalog.store_items i SET allergen_identity_epoch=i.allergen_identity_epoch+1
  FROM catalog.store_skus k WHERE k.id=i.sku_id AND k.variant_id=NEW.id;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.advance_allergen_variant_identity() FROM PUBLIC;
