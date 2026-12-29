-- Isolated Store staff catalogue access, revision checks and revocation.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (987001),(987002),(987003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000987001',987001),
 ('00000000-0000-4000-8000-000000987002',987002),
 ('00000000-0000-4000-8000-000000987003',987003);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (987002,987002,'active');
INSERT INTO merchants.stores(id,name) VALUES (987002,'Synthetic staff catalogue');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (987002,987002);
INSERT INTO catalog.products(id,title,scope_store_id) OVERRIDING SYSTEM VALUE
 VALUES (987003,'Synthetic item',987002);
INSERT INTO catalog.variants(id,product_id,label) OVERRIDING SYSTEM VALUE VALUES (987004,987003,'Unit');
INSERT INTO catalog.store_skus(id,variant_id,store_id)
 VALUES ('00000000-0000-4000-8000-000000987005',987004,987002);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty)
 VALUES ('00000000-0000-4000-8000-000000987006','00000000-0000-4000-8000-000000987005','unit',10);
INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id)
 VALUES (987002,987002,'00000000-0000-4000-8000-000000987007','unit',100,'USD',
 '00000000-0000-4000-8000-000000987005','00000000-0000-4000-8000-000000987006');
SET LOCAL session_replication_role=origin;
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (987002,987002);
DO $$
DECLARE
 owner_id uuid:='00000000-0000-4000-8000-000000987002';
 staff uuid:='00000000-0000-4000-8000-000000987001';
 outsider uuid:='00000000-0000-4000-8000-000000987003';
 op uuid:='00000000-0000-4000-8000-000000000101';
 code text; invitation uuid; r jsonb; rev bigint; version bigint;
BEGIN
 SELECT (identity.staff_policy_json()->>'version')::bigint INTO version;
 r:=identity.staff_request(op,'publish',NULL,NULL,jsonb_build_object('requestId',gen_random_uuid(),
  'expectedVersion',version,'roles',jsonb_build_array('catalog'),'maximumInvitationSeconds',3600,'maximumAccessSeconds',3600));
 IF (r->>'version')::bigint IS DISTINCT FROM version+1 THEN RAISE EXCEPTION 'Staff policy failed'; END IF;
 code:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
 r:=identity.staff_request(owner_id,'issue',987002,NULL,jsonb_build_object('requestId',gen_random_uuid(),
  'tokenHash',code,'role','catalog','invitationSeconds',3600,'accessSeconds',3600));
 invitation:=(r->'invitation'->>'id')::uuid;
 IF invitation IS NULL OR catalog.operational_store_actor(staff,987002) IS NOT NULL THEN
  RAISE EXCEPTION 'Pending invitation granted access'; END IF;
 r:=identity.staff_request(staff,'claim',NULL,NULL,jsonb_build_object('tokenHash',code,
  'requestId',gen_random_uuid(),'expectedRevision',1,'accept',true));
 IF r->>'status' IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION 'Acceptance failed: %',r; END IF;
 IF catalog.store_access(staff,987002) OR catalog.operational_store_actor(outsider,987002) IS NOT NULL OR
  catalog.operational_store_actor(staff,987003) IS NOT NULL THEN RAISE EXCEPTION 'Store scope leaked'; END IF;
 SELECT revision INTO STRICT rev FROM catalog.store_items WHERE id=987002;
 IF NOT EXISTS(SELECT FROM catalog.operational_items WHERE provider_subject=staff AND store_id=987002 AND id=987002)
  OR catalog.update_item(staff,987002,987002,rev,125,'USD',false)<>rev+1
  OR catalog.update_item(staff,987002,987002,rev,125,'USD',false)<>rev+1
  OR catalog.update_item(staff,987002,987002,rev,130,'USD',false)<>-1 THEN
  RAISE EXCEPTION 'Staff catalogue revision or replay failed'; END IF;
 r:=identity.staff_request(owner_id,'revoke',987002,invitation,jsonb_build_object(
  'requestId',gen_random_uuid(),'expectedRevision',2));
 IF r->>'status' IS DISTINCT FROM 'revoked' OR catalog.operational_store_actor(staff,987002) IS NOT NULL OR
  catalog.update_item(staff,987002,987002,rev+1,130,'USD',true)<>0 OR
  EXISTS(SELECT FROM catalog.operational_items WHERE provider_subject=staff AND store_id=987002) THEN
  RAISE EXCEPTION 'Revoked staff retained catalogue access'; END IF;
END $$;
ROLLBACK;
