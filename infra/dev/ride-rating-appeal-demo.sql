-- Add a recorded rating to the completed synthetic tip-demo ride.
DO $$
DECLARE customer uuid; ride bigint; result jsonb;
BEGIN
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=7101;
 SELECT id INTO STRICT ride FROM mobility.rides WHERE customer_person_id=7101
  AND request_id='00000000-0000-4000-8000-00000000d004' AND status='completed';
 IF (SELECT rating IS NULL FROM mobility.rides WHERE id=ride) THEN
  result:=mobility.rate_customer_ride(customer,ride,4);
  IF result->>'rating'<>'4' THEN RAISE EXCEPTION 'Synthetic ride rating failed'; END IF;
 END IF;
END;
$$;
