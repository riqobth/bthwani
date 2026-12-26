-- +goose Up
CREATE TABLE catalog.product_category_requests (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 request_id uuid NOT NULL,
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 submitted_by uuid NOT NULL,
 name_ar text NOT NULL CHECK(char_length(name_ar) BETWEEN 1 AND 120),
 parent_id bigint REFERENCES catalog.product_categories(id),
 state text NOT NULL DEFAULT 'pending' CHECK(state IN ('pending','approved','rejected')),
 category_id bigint REFERENCES catalog.product_categories(id),
 note text NOT NULL DEFAULT '' CHECK(char_length(note)<=500),
 reviewed_by uuid,
 revision bigint NOT NULL DEFAULT 1,
 UNIQUE(store_id,request_id),
 CHECK((state='pending' AND reviewed_by IS NULL AND category_id IS NULL)
  OR (state='approved' AND reviewed_by IS NOT NULL AND category_id IS NOT NULL)
  OR (state='rejected' AND reviewed_by IS NOT NULL AND category_id IS NULL))
);
CREATE UNIQUE INDEX pending_product_category_request ON catalog.product_category_requests
 (store_id,catalog.category_term(name_ar),coalesce(parent_id,0)) WHERE state='pending';
REVOKE ALL ON catalog.product_category_requests FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.category_request_json(r catalog.product_category_requests) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',r.id,'requestId',r.request_id,'storeId',r.store_id,'nameAr',r.name_ar,
  'parentId',r.parent_id,'state',r.state,'categoryId',r.category_id,'note',r.note,'revision',r.revision::text);
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.submit_category_request(subject uuid,target_store bigint,request_key uuid,requested_name text,parent bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE r catalog.product_category_requests%ROWTYPE;
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
  requested_name IS NULL OR char_length(requested_name) NOT BETWEEN 1 AND 120 OR requested_name<>btrim(requested_name)
  OR requested_name ~ '[[:cntrl:]]' OR catalog.category_term(requested_name)='' THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.category-request:'||target_store::text,0));
 SELECT * INTO r FROM catalog.product_category_requests WHERE store_id=target_store AND request_id=request_key;
 IF FOUND THEN
  IF (r.submitted_by,r.name_ar,r.parent_id) IS DISTINCT FROM (subject,requested_name,parent) THEN RETURN '409'::jsonb; END IF;
  RETURN catalog.category_request_json(r);
 END IF;
 IF parent IS NOT NULL AND NOT EXISTS(SELECT FROM catalog.product_categories WHERE id=parent AND active) THEN RETURN '409'::jsonb; END IF;
 IF EXISTS(SELECT FROM catalog.product_category_terms WHERE term=catalog.category_term(requested_name)) THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.product_category_requests(request_id,store_id,submitted_by,name_ar,parent_id)
 VALUES(request_key,target_store,subject,requested_name,parent) RETURNING * INTO r;
 RETURN catalog.category_request_json(r);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.category_request_page(subject uuid,target_store bigint,after_id bigint) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF (target_store IS NULL AND NOT catalog.shared_operator(subject)) OR
  (target_store IS NOT NULL AND NOT catalog.shared_store_access(subject,target_store)) THEN RETURN NULL; END IF;
 IF after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(catalog.category_request_json(r) ORDER BY r.id) FROM
  (SELECT * FROM catalog.product_category_requests WHERE id>after_id AND (target_store IS NULL OR store_id=target_store)
   ORDER BY id LIMIT 100) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.resolve_category_request(subject uuid,target bigint,expected bigint,decision text,linked bigint,note_value text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE r catalog.product_category_requests%ROWTYPE; chosen bigint; result jsonb;
BEGIN
 IF NOT catalog.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF decision IS NULL OR decision NOT IN ('approve','reject') OR note_value IS NULL OR char_length(note_value)>500
  OR note_value ~ '[[:cntrl:]]' OR (decision='reject' AND (linked IS NOT NULL OR btrim(note_value)=''))
  THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO r FROM catalog.product_category_requests WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF r.state<>'pending' THEN RETURN '409'::jsonb; END IF;
 IF expected IS NULL OR expected<>r.revision THEN RETURN '409'::jsonb; END IF;
 IF decision='approve' THEN
  IF linked IS NOT NULL THEN
   SELECT id INTO chosen FROM catalog.product_categories WHERE id=linked AND active FOR SHARE;
   IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  ELSE
   result:=catalog.manage_product_category(subject,'create',0,r.request_id,NULL,
    jsonb_build_object('nameAr',r.name_ar,'nameEn','','aliases','[]'::jsonb,'active',true,
     'parentId',r.parent_id,'sortOrder',0,'icon','grid'));
   IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
   chosen:=(result->>'id')::bigint;
  END IF;
 END IF;
 UPDATE catalog.product_category_requests SET state=CASE decision WHEN 'approve' THEN 'approved' ELSE 'rejected' END,
  category_id=chosen,note=note_value,reviewed_by=subject,revision=revision+1 WHERE id=target RETURNING * INTO r;
 RETURN catalog.category_request_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.category_request_json(catalog.product_category_requests),
 catalog.submit_category_request(uuid,bigint,uuid,text,bigint),catalog.category_request_page(uuid,bigint,bigint),
 catalog.resolve_category_request(uuid,bigint,bigint,text,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.submit_category_request(uuid,bigint,uuid,text,bigint),
 catalog.category_request_page(uuid,bigint,bigint),catalog.resolve_category_request(uuid,bigint,bigint,text,bigint,text) TO scope_runtime;
-- +goose Down
-- Category review decisions remain part of the catalogue audit.
