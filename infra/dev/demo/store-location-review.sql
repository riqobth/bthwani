-- Prepare a synthetic pending change only on the untouched market location.
DO $$
DECLARE merchant uuid; shop bigint; profile bigint; rev bigint;
BEGIN
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT store_id,revision INTO STRICT shop,profile FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 SELECT revision INTO rev FROM merchants.store_discovery_locations
  WHERE store_id=shop AND revision=1 AND latitude=15.3794 AND longitude=44.201 AND pending_latitude IS NULL;
 IF FOUND THEN
  IF merchants.set_store_discovery_location(merchant,shop,rev,profile,15.36,44.21)<>2 THEN
   RAISE EXCEPTION 'Synthetic location review setup failed';
  END IF;
 END IF;
END;
$$;
