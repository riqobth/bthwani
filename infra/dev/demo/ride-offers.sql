-- Prepare one requested ride for the Customer and Captain offer journey.
DO $$
DECLARE customer uuid; captain uuid; area bigint; availability bigint; result jsonb;
BEGIN
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=7101;
 SELECT provider_subject INTO STRICT captain FROM identity.identity_links WHERE person_id=971103;
 SELECT id INTO STRICT area FROM geography.service_areas WHERE name='منطقة تجربة التوصيل' AND active;
 IF EXISTS(SELECT FROM mobility.rides WHERE customer_person_id=7101
  AND request_id='00000000-0000-4000-8000-00000000d005') THEN RETURN; END IF;
 SELECT availability_revision INTO STRICT availability FROM fulfillment.captains WHERE person_id=971103;
 IF (SELECT available_until IS NULL OR available_until<=clock_timestamp() FROM fulfillment.captains WHERE person_id=971103) THEN
  IF fulfillment.set_availability(captain,availability,240)<0 THEN RAISE EXCEPTION 'Synthetic Captain unavailable'; END IF;
 END IF;
 result:=mobility.request_ride(customer,area,'نقطة عرض التجربة',area,'وجهة عرض التجربة','economy',
  '00000000-0000-4000-8000-00000000d005',NULL,NULL,NULL,NULL,NULL,NULL);
 IF result->>'id' IS NULL THEN RAISE EXCEPTION 'Synthetic ride request failed: %',result; END IF;
END;
$$;

-- Keep a separate requested ride with route pins for fare-basis review.
DO $$
DECLARE customer uuid; captain uuid; area bigint; availability bigint; result jsonb;
BEGIN
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=7101;
 SELECT provider_subject INTO STRICT captain FROM identity.identity_links WHERE person_id=971103;
 SELECT id INTO STRICT area FROM geography.service_areas WHERE name='منطقة تجربة التوصيل' AND active;
 IF EXISTS(SELECT FROM mobility.rides WHERE customer_person_id=7101
  AND request_id='00000000-0000-4000-8000-00000000d084') THEN RETURN; END IF;
 SELECT availability_revision INTO STRICT availability FROM fulfillment.captains WHERE person_id=971103;
 IF (SELECT available_until IS NULL OR available_until<=clock_timestamp() FROM fulfillment.captains WHERE person_id=971103) THEN
  IF fulfillment.set_availability(captain,availability,240)<0 THEN RAISE EXCEPTION 'Synthetic Captain unavailable'; END IF;
 END IF;
 result:=mobility.request_ride(customer,area,'نقطة أساس الأجرة',area,'وجهة أساس الأجرة','economy',
  '00000000-0000-4000-8000-00000000d084',NULL,15,44,NULL,15.01,44.01);
 IF result->>'id' IS NULL THEN RAISE EXCEPTION 'Synthetic fare-basis request failed'; END IF;
END;
$$;
