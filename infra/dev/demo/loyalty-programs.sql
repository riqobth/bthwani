-- Initial synthetic terms only. Subsequent owner revisions remain authoritative.
DO $$
DECLARE
  merchant uuid;
  operator_subject uuid;
  shop bigint;
  platform_shop bigint;
  result jsonb;
BEGIN
  SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
  SELECT l.provider_subject INTO STRICT operator_subject FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
  SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
  SELECT store_id INTO STRICT platform_shop FROM merchants.store_drafts WHERE original_name='سوق الحي التجريبي';
  IF promotions.read_loyalty_program(merchant,'store',shop) IS NULL THEN
    result:=promotions.write_loyalty_program(merchant,gen_random_uuid(),'store',shop,0,true,'YER',1,1000,ARRAY[shop],'store');
    IF result->>'revision' <> '1' THEN RAISE EXCEPTION 'Synthetic Store loyalty setup failed'; END IF;
  END IF;
  IF promotions.read_loyalty_program(operator_subject,'platform',NULL) IS NULL THEN
    result:=promotions.write_loyalty_program(operator_subject,gen_random_uuid(),'platform',NULL,0,true,'YER',1,2000,ARRAY[platform_shop],'platform');
    IF result->>'revision' <> '1' THEN RAISE EXCEPTION 'Synthetic platform loyalty setup failed'; END IF;
  END IF;
END;
$$;
