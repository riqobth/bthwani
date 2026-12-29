BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (902009),(902010) ON CONFLICT DO NOTHING;
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000902009',902009),
 ('00000000-0000-4000-8000-000000902010',902010) ON CONFLICT DO NOTHING;
INSERT INTO operators.operators(id,person_id,state) VALUES (902009,902009,'active') ON CONFLICT DO NOTHING;
INSERT INTO merchants.merchants(id,person_id,state) VALUES (902010,902010,'active') ON CONFLICT DO NOTHING;
INSERT INTO merchants.discovery_categories(id,name_ar,destination,icon,sort_order,active)
 OVERRIDING SYSTEM VALUE VALUES (902010,'تصنيف تحقق الموقع','stores','grid',10000,true);
SET LOCAL session_replication_role=origin;
DO $$
DECLARE owner uuid:='00000000-0000-4000-8000-000000902010';
 op uuid:='00000000-0000-4000-8000-000000902009';
 store bigint; rev bigint; cat bigint; second_store bigint; previous bigint;
BEGIN
 SELECT id INTO STRICT cat FROM merchants.discovery_categories WHERE active AND destination='stores' LIMIT 1;
 store:=merchants.create_draft(owner,'00000000-0000-4000-8000-000000902098','Draft location verification');
 IF store<1 THEN RAISE EXCEPTION 'Draft creation failed'; END IF;
 SELECT revision INTO STRICT rev FROM merchants.store_drafts WHERE store_id=store;
 IF merchants.save_draft_location_profile(owner,store,rev,'Draft location verification','Sanaa','Street',cat,'draft',15.3,NULL,false)<>-3 OR
  merchants.save_draft_location_profile(owner,store,rev,'Draft location verification','Sanaa','Street',cat,'draft',91,44.2,false)<>-3 OR
  merchants.save_draft_location_profile(owner,store,rev,'Draft location verification','Sanaa','Street',cat,'draft',15.3,181,false)<>-3
 THEN RAISE EXCEPTION 'Invalid coordinate accepted'; END IF;
 IF merchants.review_submission_with_location(owner,store,rev,'publish','')<>-2 THEN
  RAISE EXCEPTION 'Merchant could review submission'; END IF;
 previous:=rev;
 rev:=merchants.save_draft_location_profile(owner,store,rev,'Draft location verification','Sanaa','Street',cat,'draft',15.3,44.2,false);
 IF merchants.save_draft_location_profile(owner,store,previous,'Draft location verification','Sanaa','Street',cat,'draft',15.3,44.2,false)<>rev OR
  merchants.save_draft_location_profile(owner,store,previous,'Draft location verification','Sanaa','Street',cat,'draft',15.5,44.2,false)<>-1
 THEN RAISE EXCEPTION 'Draft replay or conflicting stale write failed'; END IF;
 IF rev<1 OR EXISTS(SELECT FROM merchants.public_store_discovery_locations WHERE id=store) THEN
  RAISE EXCEPTION 'Private selection leaked'; END IF;
 IF merchants.save_draft_location_profile(owner,store,rev,'Draft location verification','Sanaa','Street',cat,'draft',15.3,44.2,true)<>-3
 THEN RAISE EXCEPTION 'Draft consent was accepted'; END IF;
 IF merchants.save_draft_location_profile(op,store,rev,'Draft location verification','Sanaa','Street',cat,'submitted',15.3,44.2,true)<>0
 THEN RAISE EXCEPTION 'Unauthorized draft mutation'; END IF;
 rev:=merchants.save_draft_location_profile(owner,store,rev,'Draft location verification','Sanaa','Street',cat,'submitted',15.3,44.2,true);
 IF rev<1 OR EXISTS(SELECT FROM merchants.public_store_discovery_locations WHERE id=store) THEN
  RAISE EXCEPTION 'Submission leaked point'; END IF;
 IF merchants.review_submission_with_location(op,store,rev,'return_to_draft','Revise')<>rev+1 THEN
  RAISE EXCEPTION 'Return failed'; END IF;
 IF EXISTS(SELECT FROM merchants.store_drafts WHERE store_id=store AND publish_location) THEN
  RAISE EXCEPTION 'Consent survived return'; END IF;
 rev:=rev+1;
 IF merchants.review_submission_with_location(op,store,rev-1,'publish','')<>-1 THEN
  RAISE EXCEPTION 'Stale approval succeeded'; END IF;
 rev:=merchants.save_draft_location_profile(owner,store,rev,'Draft location verification','Sanaa','Street',cat,'submitted',15.4,44.3,true);
 IF merchants.review_submission_with_location(op,store,rev,'publish','')<>rev+1 THEN
  RAISE EXCEPTION 'Approval failed'; END IF;
 IF NOT EXISTS(SELECT FROM merchants.public_store_discovery_locations WHERE id=store AND latitude=15.4 AND longitude=44.3) THEN
  RAISE EXCEPTION 'Approved point missing'; END IF;
 IF merchants.review_submission_with_location(op,store,rev,'publish','')<>rev+1 THEN
  RAISE EXCEPTION 'Approval replay failed'; END IF;
 second_store:=merchants.create_draft(owner,'00000000-0000-4000-8000-000000902097','No consent verification');
 SELECT revision INTO STRICT rev FROM merchants.store_drafts WHERE store_id=second_store;
 rev:=merchants.save_draft_location_profile(owner,second_store,rev,'No consent verification','Sanaa','Street',cat,'submitted',15.1,44.1,false);
 IF rev<1 OR merchants.review_submission_with_location(op,second_store,rev,'publish','')<>rev+1 THEN
  RAISE EXCEPTION 'No-consent profile publication failed'; END IF;
 IF EXISTS(SELECT FROM merchants.public_store_discovery_locations WHERE id=second_store) OR
  EXISTS(SELECT FROM merchants.store_discovery_locations WHERE store_id=second_store AND latitude IS NOT NULL)
 THEN RAISE EXCEPTION 'Unconsented point was published'; END IF;
END $$;
ROLLBACK;
