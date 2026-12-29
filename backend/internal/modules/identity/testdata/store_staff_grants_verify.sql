-- Synthetic first-login invitation lifecycle and authority checks.
BEGIN;
INSERT INTO identity.people(id) VALUES (908001),(908002),(908003),(908004),(908005);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000908001',908001),
 ('00000000-0000-4000-8000-000000908004',908004);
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
 inv uuid:='00000000-0000-4000-8000-000000908011';
 h text:=repeat('ab',32); h2 text:=repeat('cd',32); h3 text:=repeat('ef',32); h4 text:=repeat('12',32);
 b jsonb; r jsonb; claim jsonb; n integer; agreement uuid:=gen_random_uuid();
BEGIN
 b:=jsonb_build_object('requestId',gen_random_uuid(),'expectedVersion',0,'roles',jsonb_build_array('manager','orders','catalog'),
  'maximumInvitationSeconds',600,'maximumAccessSeconds',3600);
 IF identity.staff_request(owner_subject,'publish',NULL,NULL,b)<>'null'::jsonb THEN RAISE EXCEPTION 'Policy bypass'; END IF;
 r:=identity.staff_request(op,'publish',NULL,NULL,b);
 IF r->>'version'<>'1' THEN RAISE EXCEPTION 'Policy publish: %',r; END IF;
 b:=jsonb_build_object('requestId',inv,'tokenHash',h,'role','manager','invitationSeconds',600,'accessSeconds',3600);
 IF identity.staff_request(op,'issue',908001,NULL,b)<>'null'::jsonb OR
  identity.staff_request(owner_subject,NULL,908001,NULL,b)<>'400'::jsonb THEN RAISE EXCEPTION 'Owner bypass'; END IF;
 r:=identity.staff_request(owner_subject,'issue',908001,NULL,b);
 IF r->>'issued'<>'true' OR r->'invitation'->>'status'<>'pending' OR r->'invitation'->>'personId' IS NOT NULL
  THEN RAISE EXCEPTION 'Pre-login issue: %',r; END IF;
 IF identity.staff_request(owner_subject,'issue',908001,NULL,jsonb_set(b,'{tokenHash}',to_jsonb(h2)))->>'issued'<>'false'
  THEN RAISE EXCEPTION 'Issuance retry must not return a new token'; END IF;
 IF identity.staff_request(staff,'preview',NULL,NULL,jsonb_build_object('tokenHash',h))<>'null'::jsonb
  THEN RAISE EXCEPTION 'Unlinked subject accepted'; END IF;
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES (staff,908002),(other,908003);
 r:=identity.staff_request(staff,'preview',NULL,NULL,jsonb_build_object('tokenHash',h));
 IF r->>'id'<>inv::text OR r->>'storeName'<>'Synthetic staff Store'
  OR identity.authorized_store_staff(staff,908001,'manager') IS NOT NULL THEN RAISE EXCEPTION 'Preview or consent: %',r; END IF;
 claim:=jsonb_build_object('requestId',gen_random_uuid(),'tokenHash',h,'expectedRevision',1,'accept',true);
 r:=identity.staff_request(staff,'claim',NULL,NULL,claim);
 IF r->>'status'<>'accepted' OR identity.staff_request(staff,'claim',NULL,NULL,claim)<>r
  OR identity.authorized_store_staff(staff,908001,'manager')<>908002
  OR identity.authorized_store_staff(staff,908001,'catalog') IS NOT NULL THEN RAISE EXCEPTION 'Claim: %',r; END IF;
 IF finance.list_merchant_agreement_versions(owner_subject,908001) IS DISTINCT FROM '[]'::jsonb
 THEN RAISE EXCEPTION 'Authorized empty agreement list failed'; END IF;
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES(agreement,908001,'USD',500,'order_total','platform','wallet','truncate_minor',
  tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
 IF finance.list_merchant_agreement_versions(owner_subject,908001)->0->>'versionId' IS DISTINCT FROM agreement::text
  OR finance.list_merchant_agreement_versions(staff,908001) IS NOT NULL
  OR finance.consent_merchant_agreement_version(staff,908001,agreement) IS NOT NULL
 THEN RAISE EXCEPTION 'Delegated staff obtained owner agreement access'; END IF;
 BEGIN
  PERFORM finance.request_merchant_synthetic_wallet_change(staff,gen_random_uuid(),'synthetic-a',gen_random_uuid());
  RAISE EXCEPTION 'Delegated staff changed the merchant wallet';
 EXCEPTION WHEN unique_violation OR insufficient_privilege THEN NULL; END;
 IF identity.staff_request(other,'claim',NULL,NULL,jsonb_set(claim,'{requestId}',to_jsonb(gen_random_uuid())))
  <>'null'::jsonb THEN RAISE EXCEPTION 'Consumed token replay'; END IF;
 b:=jsonb_build_object('requestId',gen_random_uuid(),'tokenHash',h2,'role','orders','invitationSeconds',600,'accessSeconds',3600);
 r:=identity.staff_request(owner_subject,'issue',908001,NULL,b);
 IF r->'invitation'->>'status'<>'pending' OR identity.authorized_store_staff(staff,908001,'manager')<>908002
  THEN RAISE EXCEPTION 'Independent invitation'; END IF;
 r:=identity.staff_request(owner_subject,'revoke',908001,inv,jsonb_build_object('requestId',gen_random_uuid(),'expectedRevision',2));
 IF r->>'status'<>'revoked' OR identity.authorized_store_staff(staff,908001,'manager') IS NOT NULL
  THEN RAISE EXCEPTION 'Revoke: %',r; END IF;
 b:=jsonb_build_object('requestId',gen_random_uuid(),'tokenHash',h4,'role','manager','invitationSeconds',600,'accessSeconds',3600);
 r:=identity.staff_request(owner_subject,'issue',908001,NULL,b);
 r:=identity.staff_request(staff,'claim',NULL,NULL,jsonb_build_object('requestId',gen_random_uuid(),
  'tokenHash',h4,'expectedRevision',1,'accept',true));
 IF r->>'status'<>'accepted' THEN RAISE EXCEPTION 'Relink setup: %',r; END IF;
 DELETE FROM identity.identity_links WHERE provider_subject=staff;
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES(staff,908002);
 IF identity.authorized_store_staff(staff,908001,'manager') IS NOT NULL
  THEN RAISE EXCEPTION 'Relinking restored revoked access'; END IF;
 UPDATE merchants.merchants SET state='suspended' WHERE id=908001;
 UPDATE merchants.merchants SET state='active' WHERE id=908001;
 IF identity.staff_request(other,'preview',NULL,NULL,jsonb_build_object('tokenHash',h2))<>'null'::jsonb
  OR identity.staff_request(other,'claim',NULL,NULL,jsonb_build_object('requestId',gen_random_uuid(),'tokenHash',h2,
   'expectedRevision',1,'accept',true))<>'409'::jsonb THEN RAISE EXCEPTION 'Owner loss restored invitation'; END IF;
 b:=jsonb_build_object('requestId',gen_random_uuid(),'tokenHash',h3,'role','catalog','invitationSeconds',600,'accessSeconds',3600);
 r:=identity.staff_request(owner_subject,'issue',908001,NULL,b);
 UPDATE identity.staff_invitations SET invitation_expires_at=clock_timestamp()-interval '1 second' WHERE id=(b->>'requestId')::uuid;
 IF identity.staff_request(other,'preview',NULL,NULL,jsonb_build_object('tokenHash',h3))<>'null'::jsonb
  OR identity.staff_request(other,'claim',NULL,NULL,jsonb_build_object('requestId',gen_random_uuid(),'tokenHash',h3,
   'expectedRevision',1,'accept',true))<>'409'::jsonb THEN RAISE EXCEPTION 'Expired invitation'; END IF;
 r:=identity.staff_request(owner_subject,'issue',908001,NULL,jsonb_build_object(
  'requestId','00000000-0000-4000-8000-000000908013','tokenHash',repeat('aa',32),'role','orders',
  'invitationSeconds',600,'accessSeconds',3600));
 IF r->'invitation'->>'status' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Race fixture failed'; END IF;
 INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES ('00000000-0000-4000-8000-000000908005',908005);
 FOR n IN 1..30 LOOP
  r:=identity.staff_request('00000000-0000-4000-8000-000000908005','preview',NULL,NULL,
   jsonb_build_object('tokenHash',repeat('00',32)));
  IF r<>'null'::jsonb THEN RAISE EXCEPTION 'Unknown token disclosed an invitation'; END IF;
 END LOOP;
 IF identity.staff_request('00000000-0000-4000-8000-000000908005','preview',NULL,NULL,
  jsonb_build_object('tokenHash',repeat('00',32)))<>'429'::jsonb
  THEN RAISE EXCEPTION 'Invitation preview rate limit missing'; END IF;
END;
$test$;
COMMIT;
