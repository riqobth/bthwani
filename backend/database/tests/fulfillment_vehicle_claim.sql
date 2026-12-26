-- Exercise the public fulfillment functions after vehicle assignment activation.
-- All fixture data and policy changes are rolled back.
BEGIN;
SET LOCAL plpgsql.check_asserts = on;

DO $$
DECLARE
    op uuid := '19995601-0000-4000-8000-000000000001';
    merchant uuid := '19995602-0000-4000-8000-000000000002';
    customer uuid := '19995603-0000-4000-8000-000000000003';
    captain uuid := '19995604-0000-4000-8000-000000000004';
    city bigint; area bigint; store bigint; item bigint; ord bigint; rev bigint;
    vehicle bigint; selection bigint; identity_rev bigint; doc bigint; reservation bigint;
    result jsonb; code text; denied boolean := false;
BEGIN
    INSERT INTO identity.people(id) VALUES (19995601),(19995602),(19995603),(19995604);
    INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
      (op,19995601),(merchant,19995602),(customer,19995603),(captain,19995604);
    INSERT INTO operators.operators VALUES (19995601,19995601,'active');
    INSERT INTO merchants.merchants VALUES (19995602,19995602,'active');
    INSERT INTO fulfillment.captains VALUES (19995604,true,clock_timestamp()+interval '1 hour');
    INSERT INTO fulfillment.vehicle_identity_authorities VALUES ('claim_test','Claim test',true);
    INSERT INTO fulfillment.vehicle_registry_reviewers VALUES (19995601,true);
    INSERT INTO fulfillment.vehicle_policy_publishers VALUES (19995601,true);
    INSERT INTO fulfillment.vehicle_assignment_operators VALUES (19995601,true);
    INSERT INTO fulfillment.vehicle_assignment_document_reviewers VALUES (19995601,true);

    result := fulfillment.register_vehicle(captain,gen_random_uuid(),'car','CLAIM100','Sedan','white');
    vehicle := (result->>'id')::bigint;
    result := fulfillment.review_registered_vehicle(op,gen_random_uuid(),vehicle,
      (result->>'revision')::bigint,'verified','ok','claim_test','CLAIMREF100',NULL);
    identity_rev := (result->>'identityRevision')::bigint;
    result := fulfillment.select_registered_vehicle(captain,gen_random_uuid(),vehicle,0);
    selection := (result->>'revision')::bigint;
    result := fulfillment.submit_captain_assignment_document(captain,gen_random_uuid(),
      vehicle,identity_rev,'vehicle_registration','REG100',current_date+30,0);
    doc := (result->>'id')::bigint;
    result := fulfillment.review_assignment_document(op,gen_random_uuid(),doc,1,'verified','ok');
    ASSERT result->>'state' = 'verified';
    PERFORM fulfillment.publish_vehicle_service_policy(op,gen_random_uuid(),'store',0,
      '{"vehicleTypes":["car"],"documents":[{"type":"vehicle_registration","expiry":"inclusive"}],"timeZone":"UTC"}');
    PERFORM fulfillment.publish_vehicle_service_policy(op,gen_random_uuid(),'ride',0,
      '{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC","rideClasses":{"economy":["car"]}}');
    PERFORM fulfillment.publish_vehicle_service_policy(op,gen_random_uuid(),'parcel',0,
      '{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC"}');
    result := fulfillment.activate_vehicle_assignment(op,gen_random_uuid(),1);
    ASSERT (result->>'active')::boolean;

    city := geography.create_city(op,'YE','Vehicle claim city');
    area := geography.create_service_area(op,city,'Vehicle claim area');
    store := merchants.create_draft(merchant,gen_random_uuid(),'Vehicle claim store');
    PERFORM merchants.save_categorized_draft(merchant,store,1,'Vehicle claim store','City','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='المطاعم'),'submitted');
    PERFORM merchants.review_submission(op,store,2,'publish','');
    PERFORM merchants.set_store_availability(merchant,store,1,true,'',true,true,next_service_area_ids=>ARRAY[area]);
    item := catalog.create_item(merchant,store,gen_random_uuid(),'Claim item','piece',100,'YER',10,true);
    PERFORM finance.credit_customer_wallet(op,19995603,gen_random_uuid(),1000,'YER');
    ord := commerce.create_order_with_tender(customer,store,gen_random_uuid(),ARRAY[item],ARRAY[1],
      'delivery',area,'Street','Recipient','bthwani',NULL,NULL,NULL,'wallet');
    ASSERT ord > 0;
    ASSERT finance.hold_order_payment_fenced(customer,ord,gen_random_uuid(),1,100,'YER') > 0;
    ASSERT commerce.transition_store_order(merchant,store,ord,1,'accept') = 2;
    ASSERT commerce.transition_store_order(merchant,store,ord,2,'mark_ready') = 3;

    EXECUTE 'SET LOCAL ROLE scope_runtime';
    ASSERT fulfillment.offer_to_bthwani_captain(customer,store,ord,3,19995604) = 0;
    rev := fulfillment.offer_to_bthwani_captain(merchant,store,ord,3,19995604);
    ASSERT rev = 4;
    rev := fulfillment.reoffer_automatic(merchant,store,ord,rev);
    ASSERT rev = 5;
    BEGIN
      PERFORM fulfillment.act(captain,ord,rev,'claim',NULL);
    EXCEPTION WHEN serialization_failure THEN denied := true;
    END;
    ASSERT denied, 'claim without vehicle binding must fail after activation';
    rev := fulfillment.claim_with_vehicle(captain,ord,rev,vehicle,selection,identity_rev);
    ASSERT rev = 6;
    ASSERT fulfillment.claim_with_vehicle(captain,ord,5,vehicle,selection,identity_rev) = 6;
    ASSERT commerce.transition_store_order(merchant,store,ord,rev,'authorize') = 7;
    ASSERT fulfillment.act(captain,ord,7,'pickup',NULL) = 8;
    EXECUTE 'RESET ROLE';
    SELECT reservation_id,handoff_code INTO reservation,code FROM fulfillment.deliveries WHERE order_id=ord;
    ASSERT reservation IS NOT NULL AND code IS NOT NULL;
    ASSERT EXISTS (SELECT FROM fulfillment.vehicle_assignment_reservations r WHERE r.id=reservation
      AND r.captain_person_id=19995604 AND r.vehicle_id=vehicle AND r.released_at IS NULL);
    EXECUTE 'SET LOCAL ROLE scope_runtime';
    ASSERT fulfillment.act(customer,ord,8,'receive',code) = 9;
    ASSERT fulfillment.act(customer,ord,8,'receive',code) = 9;
    EXECUTE 'RESET ROLE';
    ASSERT EXISTS (SELECT FROM fulfillment.vehicle_assignment_reservations r WHERE r.id=reservation
      AND r.released_at IS NOT NULL AND r.release_outcome='delivered');
    ASSERT (SELECT count(*) FROM fulfillment.events WHERE order_id=ord AND action='receive'
      AND actor_id=19995603) = 1;
END;
$$;
ROLLBACK;
