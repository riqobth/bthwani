\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (89991),(89992),(89993),(89994);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89991000-0000-4000-8000-000000000001',89991),
 ('89992000-0000-4000-8000-000000000001',89992),
 ('89993000-0000-4000-8000-000000000001',89993),
 ('89994000-0000-4000-8000-000000000001',89994);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (89991,89991,'active');
INSERT INTO operators.operators(id,person_id,state) VALUES (89994,89994,'active');
INSERT INTO fulfillment.captains(person_id,active) VALUES (89992,true),(89993,false);
DO $$
DECLARE
 owner_id uuid:='89991000-0000-4000-8000-000000000001';
 op_id uuid:='89994000-0000-4000-8000-000000000001';
 store_a bigint;
 store_b bigint;
 pub_before bigint;
 pend_before bigint;
 cap_before bigint;
 sup_before bigint;
 uns_before bigint;
 a7 jsonb;
 a30 jsonb;
BEGIN
 SELECT count(*) INTO pub_before FROM merchants.direct_stores;
 SELECT count(*) INTO pend_before FROM operators.submitted_stores;
 SELECT count(*) INTO cap_before FROM fulfillment.captains WHERE active;
 SELECT count(*) INTO sup_before FROM support.cases WHERE state='open';
 SELECT count(*) INTO uns_before FROM finance.operator_unsettled_orders;

 store_a:=merchants.create_draft(owner_id,'89991000-0000-4000-8000-000000000002','متجر التحليلات أ');
 store_b:=merchants.create_draft(owner_id,'89991000-0000-4000-8000-000000000003','متجر التحليلات ب');
 PERFORM merchants.save_draft(owner_id,store_a,1,'متجر التحليلات أ','عدن','الشارع الرئيسي','سوبرماركت','submitted');
 PERFORM merchants.save_draft(owner_id,store_b,1,'متجر التحليلات ب','عدن','شارع التسعين','مخبز','submitted');
 PERFORM merchants.review_submission(op_id,store_a,2,'publish','');
 ASSERT EXISTS (SELECT 1 FROM merchants.direct_stores WHERE id=store_a);
 ASSERT EXISTS (SELECT 1 FROM operators.submitted_stores WHERE id=store_b);

 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,created_at) VALUES
 (899910001,'89991000-0000-4000-8000-000000000011',89993,store_a,'completed','YER',300,statement_timestamp()-interval '1 day'),
 (899910002,'89991000-0000-4000-8000-000000000012',89993,store_a,'completed','YER',200,statement_timestamp()-interval '2 days'),
 (899910003,'89991000-0000-4000-8000-000000000013',89993,store_b,'completed','USD',750,statement_timestamp()-interval '3 days'),
 (899910004,'89991000-0000-4000-8000-000000000014',89993,store_a,'pending','YER',1000,statement_timestamp()-interval '4 days'),
 (899910005,'89991000-0000-4000-8000-000000000015',89993,store_a,'completed','YER',900,statement_timestamp()-interval '12 days'),
 (899910006,'89991000-0000-4000-8000-000000000016',89993,store_a,'completed','YER',400,statement_timestamp()-interval '40 days');

 INSERT INTO support.cases(order_id,customer_id,request_id,subject,state) VALUES
 (899910001,89993,'89993000-0000-4000-8000-000000000099','استفسار عن الطلب','open');

 EXECUTE 'SET LOCAL ROLE scope_runtime';
 a7:=commerce.operator_platform_analytics(7);
 ASSERT (a7->>'days')::integer=7;
 ASSERT (a7->>'until')::timestamptz-(a7->>'from')::timestamptz=interval '7 days';
 ASSERT (a7->'counts'->>'completed')::bigint>=3;
 ASSERT (a7->'counts'->>'pending')::bigint>=1;
 ASSERT (a7->'platform'->>'publishedStores')::bigint=pub_before+1;
 ASSERT (a7->'platform'->>'pendingStores')::bigint=pend_before+1;
 ASSERT (a7->'platform'->>'activeCaptains')::bigint=cap_before;
 ASSERT (a7->'platform'->>'openSupportCases')::bigint=sup_before+1;
 ASSERT (a7->'platform'->>'unsettledOrders')::bigint=uns_before;
 ASSERT jsonb_array_length(a7->'topStores')<=5;
 ASSERT EXISTS (
  SELECT 1 FROM jsonb_array_elements(a7->'topStores') e
  WHERE (e->>'storeId')::bigint=store_a AND e->>'storeName'='متجر التحليلات أ'
    AND (e->>'completedOrders')::bigint=2 AND e->>'currency'='YER' AND (e->>'totalMinor')::bigint=500
 );
 ASSERT EXISTS (
  SELECT 1 FROM jsonb_array_elements(a7->'completedSales') s
  WHERE s->>'currency'='USD' AND (s->>'totalMinor')::bigint>=750
 );

 a30:=commerce.operator_platform_analytics(30);
 ASSERT (a30->>'days')::integer=30;
 ASSERT (a30->>'until')::timestamptz-(a30->>'from')::timestamptz=interval '30 days';
 ASSERT (a30->'counts'->>'completed')::bigint=(a7->'counts'->>'completed')::bigint+1;

 BEGIN
  PERFORM commerce.operator_platform_analytics(14);
  ASSERT false;
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 BEGIN
  PERFORM commerce.operator_platform_analytics(NULL);
  ASSERT false;
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
END;
$$;
ROLLBACK;
