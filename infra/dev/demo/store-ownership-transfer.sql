-- Prepare a second synthetic Merchant for the Operator transfer journey.
-- Existing admission decisions and Store ownership are preserved on replay.
DO $$
DECLARE op uuid; merchant bigint;
BEGIN
 SELECT l.provider_subject INTO STRICT op FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT id INTO merchant FROM merchants.merchants WHERE person_id=7101;
 IF NOT FOUND THEN
  merchant:=operators.set_merchant_state(op,7101,'active');
  IF merchant<=0 THEN RAISE EXCEPTION 'Synthetic transfer Merchant admission failed'; END IF;
 END IF;
END;
$$;
