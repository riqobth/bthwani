-- Synthetic invitation and ownership-generation checks.
BEGIN;
INSERT INTO identity.people(id) VALUES (908001),(908002),(908003),(908004),(908005);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000908001',908001),
 ('00000000-0000-4000-8000-000000908002',908002),
 ('00000000-0000-4000-8000-000000908004',908004),
 ('00000000-0000-4000-8000-000000908005',908005);
INSERT INTO operators.operators(id,person_id,state) VALUES (908004,908004,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (908001,908001,'active');
INSERT INTO merchants.stores(id,name) VALUES (908001,'Synthetic staff Store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (908001,908001);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (908001,908001);
DO $test$
DECLARE
 owner_subject uuid:='00000000-0000-4000-8000-000000908001';
 staff uuid:='00000000-0000-4000-8000-000000908002';
 other uuid:='00000000-0000-4000-8000-000000908003';
 op uuid:='00000000-0000-4000-8000-000000908004';
 pending uuid:='00000000-0000-4000-8000-000000908005';
 inv uuid:='00000000-0000-4000-8000-000000908011';
 inv2 uuid:='00000000-0000-4000-8000-000000908012';
 b jsonb; r jsonb; code1 uuid; code2 uuid;
BEGIN
 b:=jsonb_build_object('requestId',gen_random_uuid(),'expectedVersion',0,'roles',jsonb_build_array('manager','orders','catalog'),
  'maximumInvitationSeconds',600,'maximumAccessSeconds',3600);
 IF identity.staff_request(staff,'publish',NULL,NULL,b)<>'null'::jsonb THEN RAISE EXCEPTION 'Non-operator policy'; END IF;
 r:=identity.staff_request(op,'publish',NULL,NULL,b);
 IF r->>'version'<>'1' THEN RAISE EXCEPTION 'Policy publish: %',r; END IF;
 code1:=(identity.staff_read(staff,'code',NULL)->>'code')::uuid;
 code2:=(identity.staff_read(pending,'code',NULL)->>'code')::uuid;
 b:=jsonb_build_object('requestId',inv,'recipientCode',code1,'role','manager','invitationSeconds',600,'accessSeconds',3600);
 IF identity.staff_request(staff,'issue',908001,NULL,b)<>'null'::jsonb OR
  identity.staff_request(staff,NULL,908001,inv,b)<>'400'::jsonb THEN RAISE EXCEPTION 'Owner bypass'; END IF;
 r:=identity.staff_request(owner_subject,'issue',908001,NULL,b);
 IF r->>'status'<>'pending' OR identity.staff_request(owner_subject,'issue',908001,NULL,b)<>r
  OR identity.authorized_store_staff(staff,908001,'manager') IS NOT NULL THEN RAISE EXCEPTION 'Issue failed: %',r; END IF;
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES(other,908003);
 b:=jsonb_build_object('requestId',gen_random_uuid(),'expectedRevision',1,'accept',true);
 IF identity.staff_request(other,'decide',NULL,inv,b)<>'null'::jsonb THEN RAISE EXCEPTION 'Wrong recipient'; END IF;
 r:=identity.staff_request(staff,'decide',NULL,inv,b);
 IF r->>'status'<>'accepted' OR identity.staff_request(staff,'decide',NULL,inv,b)<>r OR
  identity.authorized_store_staff(staff,908001,'manager')<>908002 OR
  identity.authorized_store_staff(staff,908001,'catalog') IS NOT NULL THEN RAISE EXCEPTION 'Acceptance: %',r; END IF;
 b:=jsonb_build_object('requestId',inv2,'recipientCode',code2,'role','orders','invitationSeconds',600,'accessSeconds',3600);
 r:=identity.staff_request(owner_subject,'issue',908001,NULL,b);
 IF r->>'status'<>'pending' OR identity.authorized_store_staff(staff,908001,'manager')<>908002
  THEN RAISE EXCEPTION 'Independent grant failed'; END IF;
 UPDATE merchants.merchants SET state='suspended' WHERE id=908001;
 UPDATE merchants.merchants SET state='active' WHERE id=908001;
 IF identity.authorized_store_staff(staff,908001,'manager') IS NOT NULL OR
  identity.staff_request(pending,'decide',NULL,inv2,jsonb_build_object('requestId',gen_random_uuid(),'expectedRevision',1,'accept',true))<>'409'::jsonb
  THEN RAISE EXCEPTION 'Owner loss restored access'; END IF;
 b:=jsonb_build_object('requestId','00000000-0000-4000-8000-000000908013','recipientCode',code2,'role','manager',
  'invitationSeconds',600,'accessSeconds',3600);
 r:=identity.staff_request(owner_subject,'issue',908001,NULL,b);
 IF r->>'status'<>'pending' THEN RAISE EXCEPTION 'Fresh issue: %',r; END IF;
END;
$test$;
COMMIT;
