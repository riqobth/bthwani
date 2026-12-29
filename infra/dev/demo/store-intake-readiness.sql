-- Start the synthetic Store in contact-only mode. Preserve subsequent edits.
DO $$
DECLARE merchant uuid; shop bigint; result jsonb;
BEGIN
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 IF NOT EXISTS(SELECT FROM merchants.store_business_contact_versions WHERE store_id=shop) THEN
  result:=merchants.set_store_business_contact(merchant,shop,'00000000-0000-4000-8000-00000000d2a0',0,true,NULL,NULL);
  IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Synthetic contact-only setup failed'; END IF;
 END IF;
END;
$$;
