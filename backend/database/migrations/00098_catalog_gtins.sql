-- +goose Up
-- GTINs identify a Store SKU. Store scope prevents ambiguous cross-Store matches.
-- +goose StatementBegin
CREATE FUNCTION catalog.valid_gtin(code text) RETURNS boolean
LANGUAGE plpgsql IMMUTABLE STRICT SET search_path=pg_catalog AS $$
DECLARE total integer:=0; i integer;
BEGIN
 IF char_length(code)<>14 OR code !~ '^[0-9]{14}$' OR code='00000000000000' THEN RETURN false; END IF;
 FOR i IN 1..14 LOOP
   total:=total+substring(code,i,1)::integer * CASE WHEN i%2=1 THEN 3 ELSE 1 END;
 END LOOP;
 RETURN total%10=0;
END;
$$;
-- +goose StatementEnd
CREATE TABLE catalog.sku_gtins (
 sku_id uuid PRIMARY KEY,
 store_id bigint NOT NULL,
 gtin text NOT NULL CHECK(catalog.valid_gtin(gtin)),
 UNIQUE(store_id,gtin),
 FOREIGN KEY(sku_id,store_id) REFERENCES catalog.store_skus(id,store_id)
);
REVOKE ALL ON catalog.sku_gtins FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_gtin(subject uuid,target_store bigint,target_item bigint)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(g.gtin,'') FROM catalog.owner_items o
 JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
 LEFT JOIN catalog.sku_gtins g ON g.sku_id=i.sku_id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.set_owner_gtin(subject uuid,target_store bigint,target_item bigint,expected text,next_code text)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE sku uuid; existing text;
BEGIN
 IF expected IS NULL OR next_code IS NULL OR (expected<>'' AND NOT catalog.valid_gtin(expected))
   OR (next_code<>'' AND NOT catalog.valid_gtin(next_code)) THEN RETURN 400; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.gtin:'||target_store::text,0));
 SELECT i.sku_id INTO sku FROM catalog.owner_items o JOIN catalog.store_items i ON i.id=o.id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item FOR UPDATE OF i;
 IF NOT FOUND THEN RETURN 404; END IF;
 SELECT gtin INTO existing FROM catalog.sku_gtins WHERE sku_id=sku;
 existing:=coalesce(existing,'');
 IF existing=next_code THEN RETURN 200; END IF;
 IF existing<>expected THEN RETURN 409; END IF;
 IF next_code<>'' AND EXISTS(SELECT FROM catalog.sku_gtins WHERE store_id=target_store AND gtin=next_code AND sku_id<>sku)
   THEN RETURN 409; END IF;
 DELETE FROM catalog.sku_gtins WHERE sku_id=sku;
 IF next_code<>'' THEN INSERT INTO catalog.sku_gtins(sku_id,store_id,gtin) VALUES(sku,target_store,next_code); END IF;
 RETURN 200;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_gtin_items(subject uuid,target_store bigint,code text)
RETURNS TABLE(item_id bigint) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT o.id FROM catalog.owner_items o JOIN catalog.store_items i ON i.id=o.id
 JOIN catalog.sku_gtins g ON g.sku_id=i.sku_id AND g.store_id=o.store_id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND g.gtin=code ORDER BY o.id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.valid_gtin(text),catalog.owner_gtin(uuid,bigint,bigint),
 catalog.set_owner_gtin(uuid,bigint,bigint,text,text),catalog.owner_gtin_items(uuid,bigint,text) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION catalog.owner_gtin(uuid,bigint,bigint),
 catalog.set_owner_gtin(uuid,bigint,bigint,text,text),catalog.owner_gtin_items(uuid,bigint,text) TO scope_runtime;
-- +goose Down
-- Forward recovery preserves assigned identifiers.
