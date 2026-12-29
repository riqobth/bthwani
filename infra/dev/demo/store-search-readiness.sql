-- Publish a synthetic About page only when the Store has no prior About decision.
DO $$
DECLARE merchant uuid; shop bigint; result jsonb;
BEGIN
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 IF NOT EXISTS(SELECT FROM content.store_page_events WHERE store_id=shop AND kind='about') THEN
  result:=content.change_store_page(merchant,shop,'about',0,'00000000-0000-4000-8000-00000000d2b0',
   'published','مخبز التجربة يقدم خبزًا طازجًا يوميًا.','Test bakery offering fresh bread daily.');
  IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Synthetic Store search setup failed'; END IF;
 END IF;
END;
$$;
