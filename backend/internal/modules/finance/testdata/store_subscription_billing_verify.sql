BEGIN;
DO $$
DECLARE
 op uuid := '00000000-0000-4000-8000-000000909881';
 owner_subject uuid := '00000000-0000-4000-8000-000000902002';
 outsider uuid := '00000000-0000-4000-8000-000000902003';
 sub jsonb; result jsonb; next_page jsonb; sub_id bigint; invoice_id bigint; rev integer; cursor_id bigint;
BEGIN
 INSERT INTO identity.people(id) VALUES (909881) ON CONFLICT DO NOTHING;
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
  (op,909881),(owner_subject,902002) ON CONFLICT DO NOTHING;
 INSERT INTO operators.operators(id,person_id,state) VALUES (909881,909881,'active') ON CONFLICT DO NOTHING;
 INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (902002,902002);
 sub:=finance.create_service_subscription(op,gen_random_uuid(),'store',902002,'merchant_pro','باقة المتجر','YER',500000,7);
 sub_id:=(sub->>'id')::bigint;
 invoice_id:=(sub->'invoices'->0->>'id')::bigint;
 IF sub_id IS NULL OR invoice_id IS NULL THEN RAISE EXCEPTION 'Subscription creation failed: %',sub; END IF;
 -- A customer subscription with the same numeric identifier must not be exposed.
 PERFORM finance.create_service_subscription(op,gen_random_uuid(),'customer',902002,'customer_pro','Customer','YER',100,7);
 IF finance.store_subscription_billing(outsider,902002,NULL)<>'403'::jsonb OR
    finance.store_subscription_billing(owner_subject,902003,NULL)<>'403'::jsonb OR
    finance.store_subscription_billing(owner_subject,902002,0)<>'400'::jsonb THEN
  RAISE EXCEPTION 'Store billing authorization or input validation failed'; END IF;
 result:=finance.store_subscription_billing(owner_subject,902002,NULL);
 IF jsonb_array_length(result)<>1 OR (result->0->>'id')::bigint<>sub_id OR
    result->0->>'entitlementState'<>'active' OR result->0->'entitlementActive'<>'true'::jsonb OR
    result->0->'invoice'->>'state'<>'open' OR
    finance.store_subscription_billing(owner_subject,902002,sub_id)<>'[]'::jsonb THEN
  RAISE EXCEPTION 'Unexpected billing projection: %',result; END IF;
 PERFORM finance.mark_subscription_invoice_past_due(op,invoice_id,'Internal review reason');
 result:=finance.store_subscription_billing(owner_subject,902002,NULL);
 IF result->0->>'entitlementState'<>'grace_period' OR result->0->'entitlementActive'<>'true'::jsonb OR
    result->0->'invoice'->>'state'<>'past_due' OR result::text LIKE '%Internal review reason%' THEN
  RAISE EXCEPTION 'Grace period or privacy failed: %',result; END IF;
 UPDATE finance.service_subscriptions SET grace_ends_at=clock_timestamp()-interval '1 minute' WHERE id=sub_id;
 result:=finance.store_subscription_billing(owner_subject,902002,NULL);
 IF result->0->>'entitlementState'<>'grace_period' OR result->0->'entitlementActive'<>'false'::jsonb THEN
  RAISE EXCEPTION 'Expired grace still grants access: %',result; END IF;
 SELECT revision INTO rev FROM finance.service_subscriptions WHERE id=sub_id;
 PERFORM finance.suspend_expired_grace_subscription(op,sub_id,rev);
 result:=finance.store_subscription_billing(owner_subject,902002,NULL);
 IF result->0->>'entitlementState'<>'suspended' OR result->0->'entitlementActive'<>'false'::jsonb THEN
  RAISE EXCEPTION 'Suspension not reflected: %',result; END IF;
 PERFORM finance.mark_subscription_invoice_paid(op,invoice_id);
 result:=finance.store_subscription_billing(owner_subject,902002,NULL);
 IF result->0->>'entitlementState'<>'active' OR result->0->'entitlementActive'<>'true'::jsonb OR
    result->0->'invoice'->>'state'<>'paid' THEN RAISE EXCEPTION 'Recovery not reflected: %',result; END IF;
 -- Exercise real cursor boundaries with more than one page.
 FOR n IN 1..31 LOOP
  PERFORM finance.create_service_subscription(op,gen_random_uuid(),'store',902002,'page_test','Page test','YER',n,7);
 END LOOP;
 result:=finance.store_subscription_billing(owner_subject,902002,NULL);
 IF jsonb_array_length(result)<>30 THEN RAISE EXCEPTION 'First billing page size: %',result; END IF;
 cursor_id:=(result->29->>'id')::bigint;
 next_page:=finance.store_subscription_billing(owner_subject,902002,cursor_id);
 IF jsonb_array_length(next_page)<>2 OR (next_page->0->>'id')::bigint>=cursor_id OR
    (next_page->1->>'id')::bigint<>sub_id OR
    finance.store_subscription_billing(owner_subject,902002,(next_page->1->>'id')::bigint)<>'[]'::jsonb THEN
  RAISE EXCEPTION 'Billing cursor overlap or omission: %',next_page; END IF;
 UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE person_id=902002 AND store_id=902002;
 IF finance.store_subscription_billing(owner_subject,902002,NULL)<>'403'::jsonb THEN
  RAISE EXCEPTION 'Revoked owner retained billing access'; END IF;
END $$;
ROLLBACK;
