BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (902009);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000902002',902002),
 ('00000000-0000-4000-8000-000000902009',902009) ON CONFLICT DO NOTHING;
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (902002,902002) ON CONFLICT DO NOTHING;
INSERT INTO operators.operators(id,person_id,state) VALUES (902009,902009,'active');
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,revision,
 handover_method,delivery_source,delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name)
 OVERRIDING SYSTEM VALUE VALUES (990902099,'00000000-0000-4000-8000-000000902099',902009,902002,
 'ready','YER',1000,1,'delivery','bthwani',909559,'Sanaa','Sabeen','Original address','Synthetic recipient');
SET LOCAL session_replication_role=origin;
DO $$
DECLARE profile bigint; rev bigint; original_order jsonb; owner uuid:='00000000-0000-4000-8000-000000902002';
 op uuid:='00000000-0000-4000-8000-000000902009';
BEGIN
 SELECT to_jsonb(o) INTO STRICT original_order FROM commerce.orders o WHERE id=990902099;
 SELECT revision INTO STRICT profile FROM merchants.store_drafts WHERE store_id=902002;
 rev:=merchants.set_store_discovery_location(owner,902002,0,profile,15.3,44.2);
 IF rev<>1 THEN RAISE EXCEPTION 'Initial publication failed'; END IF;
 rev:=merchants.set_store_discovery_location(owner,902002,rev,profile,15.4,44.3);
 IF rev<>2 OR NOT EXISTS(SELECT FROM merchants.public_store_discovery_locations WHERE id=902002 AND latitude=15.3)
 THEN RAISE EXCEPTION 'Pending change replaced published point'; END IF;
 IF merchants.review_store_discovery_location(owner,902002,rev,true,'Invalid actor')<>-2 THEN
  RAISE EXCEPTION 'Merchant could review location'; END IF;
 rev:=merchants.set_store_discovery_location(owner,902002,rev,profile,NULL,NULL);
 IF rev<>3 OR EXISTS(SELECT FROM merchants.public_store_discovery_locations WHERE id=902002) OR
  EXISTS(SELECT FROM merchants.store_discovery_locations WHERE store_id=902002 AND pending_latitude IS NOT NULL)
 THEN RAISE EXCEPTION 'Withdrawal failed'; END IF;
 IF merchants.review_store_discovery_location(op,902002,2,true,'Stale')<>-1 THEN
  RAISE EXCEPTION 'Withdrawn proposal was approved'; END IF;
 rev:=merchants.set_store_discovery_location(owner,902002,rev,profile,15.6,44.4);
 IF rev<>4 OR EXISTS(SELECT FROM merchants.public_store_discovery_locations WHERE id=902002)
 THEN RAISE EXCEPTION 'Withdrawal bypassed review'; END IF;
 IF merchants.review_store_discovery_location(op,902002,rev,false,'Incorrect point')<>5 THEN
  RAISE EXCEPTION 'Rejection failed'; END IF;
 IF merchants.review_store_discovery_location(op,902002,rev,false,'Incorrect point')<>5 OR
  merchants.review_store_discovery_location(op,902002,rev,true,'Changed decision')<>-1 THEN
  RAISE EXCEPTION 'Review retry failed'; END IF;
 rev:=merchants.set_store_discovery_location(owner,902002,5,profile,15.7,44.5);
 UPDATE merchants.store_drafts SET revision=revision+1 WHERE store_id=902002;
 IF merchants.review_store_discovery_location(op,902002,rev,true,'Stale profile')<>-1 THEN
  RAISE EXCEPTION 'Stale profile proposal was approved'; END IF;
 SELECT revision INTO STRICT profile FROM merchants.store_drafts WHERE store_id=902002;
 SELECT revision INTO STRICT rev FROM merchants.store_discovery_locations WHERE store_id=902002;
 rev:=merchants.set_store_discovery_location(owner,902002,rev,profile,15.8,44.6);
 IF merchants.review_store_discovery_location(op,902002,rev,true,'Verified location')<>rev+1 THEN
  RAISE EXCEPTION 'Approval failed'; END IF;
 IF NOT EXISTS(SELECT FROM merchants.public_store_discovery_locations WHERE id=902002 AND latitude=15.8) THEN
  RAISE EXCEPTION 'Approved point was not published'; END IF;
 UPDATE merchants.store_drafts SET revision=revision+1 WHERE store_id=902002;
 IF NOT EXISTS(SELECT FROM merchants.public_store_discovery_locations WHERE id=902002 AND latitude=15.8) THEN
  RAISE EXCEPTION 'Unrelated profile revision removed point'; END IF;
 IF (SELECT to_jsonb(o) FROM commerce.orders o WHERE id=990902099) IS DISTINCT FROM original_order THEN
  RAISE EXCEPTION 'Location review changed a confirmed order'; END IF;
 IF jsonb_array_length(merchants.operator_store_location_reviews(op,902002,NULL))<>2 OR
  merchants.operator_store_location_reviews(owner,902002,NULL) IS NOT NULL THEN
  RAISE EXCEPTION 'Review audit authorization or history failed'; END IF;
END $$;
ROLLBACK;
