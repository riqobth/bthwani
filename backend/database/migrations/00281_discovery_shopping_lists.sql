-- +goose Up
CREATE TABLE discovery.shopping_lists (
 customer_id bigint PRIMARY KEY REFERENCES identity.people(id),
 revision bigint NOT NULL DEFAULT 0 CHECK (revision BETWEEN 0 AND 9007199254740991),
 lists jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(lists)='array')
);

-- +goose StatementBegin
CREATE FUNCTION discovery.valid_shopping_lists(value jsonb, previous jsonb) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
 entry jsonb; line jsonb; list_id text; label text; key text; store_key text;
 ids jsonb := '{}'::jsonb; keys jsonb; stores jsonb; old_keys jsonb;
 store_count integer; v_store_id bigint; v_item_id bigint; quantity integer;
BEGIN
 IF jsonb_typeof(value) IS DISTINCT FROM 'array' OR octet_length(value::text)>100000 THEN RETURN false; END IF;
 IF jsonb_array_length(value)>20 THEN RETURN false; END IF;
 SELECT coalesce(jsonb_object_agg((l->>'storeId')||'.'||(l->>'itemId'),true),'{}'::jsonb)
 INTO old_keys FROM jsonb_array_elements(previous) p
 CROSS JOIN LATERAL jsonb_array_elements(p->'items') l;
 FOR entry IN SELECT * FROM jsonb_array_elements(value) LOOP
  IF jsonb_typeof(entry) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
  IF NOT entry ?& ARRAY['id','name','items']
    OR entry - ARRAY['id','name','items'] <> '{}'::jsonb
    OR jsonb_typeof(entry->'id') IS DISTINCT FROM 'string'
    OR jsonb_typeof(entry->'name') IS DISTINCT FROM 'string'
    OR jsonb_typeof(entry->'items') IS DISTINCT FROM 'array' THEN RETURN false; END IF;
  list_id:=entry->>'id'; label:=entry->>'name';
  IF list_id='00000000-0000-0000-0000-000000000000' OR list_id !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
   OR ids ? list_id OR char_length(label) NOT BETWEEN 1 AND 80 OR label<>btrim(label)
   OR label ~ '[[:cntrl:]]' OR jsonb_array_length(entry->'items') NOT BETWEEN 1 AND 50 THEN RETURN false; END IF;
  ids:=ids||jsonb_build_object(list_id,true); keys:='{}'; stores:='{}'; store_count:=0;
  FOR line IN SELECT * FROM jsonb_array_elements(entry->'items') LOOP
   IF jsonb_typeof(line) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
   IF NOT line ?& ARRAY['storeId','itemId','quantity']
    OR line - ARRAY['storeId','itemId','quantity'] <> '{}'::jsonb
    OR jsonb_typeof(line->'storeId') IS DISTINCT FROM 'number'
    OR jsonb_typeof(line->'itemId') IS DISTINCT FROM 'number'
    OR jsonb_typeof(line->'quantity') IS DISTINCT FROM 'number'
    OR (line->>'storeId') !~ '^[1-9][0-9]{0,15}$'
    OR (line->>'itemId') !~ '^[1-9][0-9]{0,15}$'
    OR (line->>'quantity') !~ '^[1-9][0-9]{0,4}$' THEN RETURN false; END IF;
   v_store_id:=(line->>'storeId')::bigint; v_item_id:=(line->>'itemId')::bigint; quantity:=(line->>'quantity')::integer;
   IF v_store_id>9007199254740991 OR v_item_id>9007199254740991 OR quantity>10000 THEN RETURN false; END IF;
   key:=v_store_id::text||'.'||v_item_id::text; store_key:=v_store_id::text;
   IF keys ? key THEN RETURN false; END IF;
   IF NOT (stores ? store_key) THEN store_count:=store_count+1; stores:=stores||jsonb_build_object(store_key,true); END IF;
   IF store_count>10 THEN RETURN false; END IF;
   keys:=keys||jsonb_build_object(key,true);
   -- Retain an owner's old reference after an offer is withdrawn. New references must be public.
   IF NOT (old_keys ? key) AND NOT EXISTS(SELECT FROM catalog.public_store_items p WHERE p.id=v_item_id AND p.store_id=v_store_id)
    THEN RETURN false; END IF;
  END LOOP;
 END LOOP;
 RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.valid_shopping_lists(value jsonb, previous jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION discovery.shopping_lists(subject uuid, expected bigint, desired jsonb) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; current_revision bigint; current_lists jsonb;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL AND desired IS NULL THEN
  SELECT revision,lists INTO current_revision,current_lists FROM discovery.shopping_lists WHERE customer_id=actor;
  RETURN jsonb_build_object('revision',coalesce(current_revision,0)::text,'lists',coalesce(current_lists,'[]'::jsonb));
 END IF;
 IF expected IS NULL OR expected<0 OR expected>=9007199254740991 OR desired IS NULL THEN RETURN '400'::jsonb; END IF;
 INSERT INTO discovery.shopping_lists(customer_id) VALUES(actor) ON CONFLICT DO NOTHING;
 SELECT revision,lists INTO current_revision,current_lists FROM discovery.shopping_lists WHERE customer_id=actor FOR UPDATE;
 IF current_revision<>expected THEN
  IF current_revision=expected+1 AND current_lists=desired THEN
   RETURN jsonb_build_object('revision',current_revision::text,'lists',current_lists);
  END IF;
  RETURN '409'::jsonb;
 END IF;
 IF NOT discovery.valid_shopping_lists(desired,current_lists) THEN RETURN '400'::jsonb; END IF;
 UPDATE discovery.shopping_lists SET revision=revision+1,lists=desired WHERE customer_id=actor
 RETURNING revision,lists INTO current_revision,current_lists;
 RETURN jsonb_build_object('revision',current_revision::text,'lists',current_lists);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION discovery.shopping_lists(subject uuid, expected bigint, desired jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION discovery.shopping_lists(subject uuid, expected bigint, desired jsonb) TO scope_runtime;
