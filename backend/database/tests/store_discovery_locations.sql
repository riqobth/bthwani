BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (93201),(93202),(93203);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('93201000-0000-4000-8000-000000000001',93201),
 ('93202000-0000-4000-8000-000000000001',93202),
 ('93203000-0000-4000-8000-000000000001',93203);
INSERT INTO operators.operators(id,person_id,state) VALUES (93201,93201,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (93202,93202,'active'),(93203,93203,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid:='93201000-0000-4000-8000-000000000001';
 owner uuid:='93202000-0000-4000-8000-000000000001';
 other uuid:='93203000-0000-4000-8000-000000000001';
 category bigint; store bigint;
BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','merchants.store_discovery_locations','SELECT,INSERT,UPDATE,DELETE');
 SELECT (c->>'id')::bigint INTO category FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) c
  WHERE c->>'destination'='stores' LIMIT 1;
 store:=merchants.create_draft(owner,gen_random_uuid(),'متجر نقطة عامة');
 PERFORM set_config('bthwani.test_store',store::text,true);
 ASSERT merchants.set_store_discovery_location(owner,store,0,1,15,44)=-2;
 ASSERT merchants.save_categorized_draft(owner,store,1,'متجر نقطة عامة','عدن','شارع 1',category,'submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 ASSERT NOT EXISTS(SELECT FROM merchants.public_store_discovery_locations WHERE id=store);
 ASSERT merchants.set_store_discovery_location(other,store,0,3,15,44)=-2;
 ASSERT merchants.set_store_discovery_location(owner,store,0,2,15,44)=-1;
 ASSERT merchants.set_store_discovery_location(owner,store,0,3,91,44)=-3;
 ASSERT merchants.set_store_discovery_location(owner,store,0,3,15,NULL)=-3;
 ASSERT merchants.set_store_discovery_location(owner,store,0,3,15,44)=1;
 ASSERT merchants.set_store_discovery_location(owner,store,0,3,15,44)=1;
 ASSERT merchants.set_store_discovery_location(owner,store,0,3,16,44)=-1;
 ASSERT EXISTS(SELECT FROM merchants.public_store_discovery_locations WHERE id=store AND latitude=15 AND longitude=44);
 ASSERT NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=store);
 ASSERT NOT EXISTS(SELECT FROM merchants.owner_store_discovery_locations WHERE store_id=store AND provider_subject=other);
 ASSERT merchants.set_store_discovery_location(owner,store,1,3,NULL,NULL)=2;
 ASSERT NOT EXISTS(SELECT FROM merchants.public_store_discovery_locations WHERE id=store);
 ASSERT merchants.set_store_discovery_location(owner,store,2,3,15,44)=3;
END;
$$;
RESET ROLE;
UPDATE merchants.store_drafts SET address='شارع جديد',revision=revision+1 WHERE store_id=current_setting('bthwani.test_store')::bigint;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE store bigint:=current_setting('bthwani.test_store')::bigint;
 owner uuid:='93202000-0000-4000-8000-000000000001';
BEGIN
 ASSERT NOT EXISTS(SELECT FROM merchants.public_store_discovery_locations WHERE id=store);
 ASSERT merchants.set_store_discovery_location(owner,store,3,3,15,44)=-1;
 ASSERT EXISTS(SELECT FROM merchants.owner_store_discovery_locations WHERE store_id=store AND revision=4 AND latitude IS NULL);
 ASSERT merchants.set_store_discovery_location(owner,store,4,4,15,44)=5;
END;
$$;
RESET ROLE;
UPDATE merchants.merchants SET state='suspended' WHERE id=93202;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 ASSERT NOT EXISTS(SELECT FROM merchants.public_store_discovery_locations WHERE id=current_setting('bthwani.test_store')::bigint);
 ASSERT merchants.set_store_discovery_location('93202000-0000-4000-8000-000000000001',current_setting('bthwani.test_store')::bigint,5,4,NULL,NULL)=-2;
END;
$$;
RESET ROLE;
ROLLBACK;
