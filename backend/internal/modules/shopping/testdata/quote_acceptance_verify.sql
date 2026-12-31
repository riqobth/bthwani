-- Isolated local-market synthetic journey. Deliberately stops before purchase.
DO $$
DECLARE customer uuid; operator_subject uuid; area_id bigint; site_id bigint;
 target_request_id bigint; request_revision bigint; quoted_revision bigint; accepted_revision bigint;
 expired_request_id bigint; expired_request_revision bigint; expired_quote_revision bigint;
 site_result jsonb; product_url text:='https://shop-verify.example/item/synthetic-1';
 request_key uuid:='00000000-0000-4000-8000-000000903911';
BEGIN
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=1;
 SELECT provider_subject INTO STRICT operator_subject FROM identity.identity_links WHERE person_id=5;
 SELECT id INTO STRICT area_id FROM geography.service_areas WHERE active ORDER BY id LIMIT 1;
 site_result:=shopping.save_site(operator_subject,0,'00000000-0000-4000-8000-000000903910',NULL,
  'متجر اختبار التسوق','shop-verify.example',true);
 site_id:=(site_result->>'id')::bigint;
 SELECT id,revision INTO STRICT target_request_id,request_revision
 FROM shopping.create_request_for_site(customer,request_key,product_url,'لون تجريبي: أزرق',2,
  jsonb_build_object('kind','manual','serviceAreaId',area_id,'address','عنوان تسليم تجريبي','recipientName','عميل تجريبي'),site_id);
 quoted_revision:=shopping.issue_quote_with_estimate(operator_subject,target_request_id,request_revision,1,'YER',
  2500,700,300,500,clock_timestamp()+interval '1 day',clock_timestamp()+interval '5 days');
 accepted_revision:=shopping.accept_quote(customer,target_request_id,quoted_revision,1);
 IF accepted_revision<>quoted_revision+1
  OR (SELECT state FROM shopping.requests WHERE id=target_request_id)<>'accepted'
  OR (SELECT accepted_quote_revision FROM shopping.requests WHERE id=target_request_id)<>1
  OR (SELECT product_minor+international_ship_minor+duties_fees_minor+local_delivery_minor
      FROM shopping.quotes WHERE shopping.quotes.request_id=target_request_id AND revision=1)<>4000
  OR EXISTS(SELECT FROM shopping.purchase_attempts WHERE shopping.purchase_attempts.request_id=target_request_id) THEN
  RAISE EXCEPTION 'Synthetic quote acceptance failed or began an external purchase';
 END IF;
 SELECT id,revision INTO STRICT expired_request_id,expired_request_revision
 FROM shopping.create_request_for_site(customer,'00000000-0000-4000-8000-000000903912',product_url,'لون تجريبي: أحمر',1,
  jsonb_build_object('kind','manual','serviceAreaId',area_id,'address','عنوان تسليم تجريبي','recipientName','عميل تجريبي'),site_id);
 expired_quote_revision:=shopping.issue_quote_with_estimate(operator_subject,expired_request_id,expired_request_revision,1,'YER',
  1800,600,200,400,clock_timestamp()+interval '1 day',clock_timestamp()+interval '5 days');
 UPDATE shopping.quotes SET expires_at=clock_timestamp()-interval '1 second'
 WHERE request_id=expired_request_id AND revision=1;
 BEGIN
  PERFORM shopping.accept_quote(customer,expired_request_id,expired_quote_revision,1);
  RAISE EXCEPTION 'Expired quote was accepted';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN
  NULL;
 END;
 IF (SELECT state FROM shopping.requests WHERE id=expired_request_id)<>'quoted'
  OR (SELECT accepted_quote_revision FROM shopping.requests WHERE id=expired_request_id) IS NOT NULL
  OR (SELECT accepted_at FROM shopping.quotes WHERE request_id=expired_request_id AND revision=1) IS NOT NULL
  OR EXISTS(SELECT FROM shopping.purchase_attempts WHERE shopping.purchase_attempts.request_id=expired_request_id) THEN
  RAISE EXCEPTION 'Expired quote changed request state or began an external purchase';
 END IF;
END $$;
