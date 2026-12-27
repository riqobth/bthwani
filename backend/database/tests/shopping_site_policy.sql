-- Initial sites are withdrawn and publication requires a separately provisioned publisher.
BEGIN;
INSERT INTO identity.people(id) VALUES (992971),(992972);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('a0000000-0000-4000-8000-000000000971',992971),
 ('a0000000-0000-4000-8000-000000000972',992972);
INSERT INTO operators.operators(id,person_id,state) VALUES
 (992971,992971,'active'),(992972,992972,'active');
INSERT INTO shopping.site_publishers(person_id) VALUES (992971);
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 publisher uuid:='a0000000-0000-4000-8000-000000000971';
 ordinary uuid:='a0000000-0000-4000-8000-000000000972';
 key uuid:='b0000000-0000-4000-8000-000000000971';
 site jsonb;
 result jsonb;
BEGIN
 IF has_function_privilege(current_user,'shopping.create_request_with_destination(uuid,uuid,text,text,bigint,jsonb)','EXECUTE') THEN
  RAISE EXCEPTION 'site-free creation is available to runtime';
 END IF;
 IF shopping.list_sites(NULL,false)<>'[]'::jsonb THEN
  RAISE EXCEPTION 'unapproved sites were published by default';
 END IF;
 IF shopping.list_sites(ordinary,true) IS NOT NULL OR
    shopping.save_site(ordinary,0,key,NULL,'Synthetic','policy.example',true) IS NOT NULL THEN
  RAISE EXCEPTION 'ordinary operator can manage site policy';
 END IF;
 site:=shopping.save_site(publisher,0,key,NULL,'Synthetic','policy.example',true);
 IF site->>'domain'<>'policy.example' OR site->>'revision'<>'1' THEN
  RAISE EXCEPTION 'publisher could not publish site';
 END IF;
 IF shopping.save_site(publisher,0,key,NULL,'Synthetic','policy.example',true)<>site THEN
  RAISE EXCEPTION 'site creation did not replay';
 END IF;
 result:=shopping.save_site(publisher,(site->>'id')::bigint,NULL,1,'Synthetic','policy.example',false);
 IF result->>'active'<>'false' OR result->>'revision'<>'2' OR shopping.list_sites(NULL,false)<>'[]'::jsonb THEN
  RAISE EXCEPTION 'site withdrawal did not remove it from discovery';
 END IF;
 IF shopping.save_site(publisher,(site->>'id')::bigint,NULL,1,'Synthetic','policy.example',false)<>result THEN
  RAISE EXCEPTION 'site update did not replay';
 END IF;
 IF shopping.save_site(publisher,(site->>'id')::bigint,NULL,1,'Changed','policy.example',true)<>'409'::jsonb THEN
  RAISE EXCEPTION 'conflicting site update did not fail';
 END IF;
 PERFORM shopping.save_site(publisher,(site->>'id')::bigint,NULL,2,'Changed','policy.example',true);
 IF shopping.save_site(publisher,0,key,NULL,'Synthetic','policy.example',true)<>site OR
    shopping.save_site(publisher,(site->>'id')::bigint,NULL,1,'Synthetic','policy.example',false)<>result THEN
  RAISE EXCEPTION 'historical publication replay changed after a later revision';
 END IF;
 IF shopping.save_site(publisher,(site->>'id')::bigint,NULL,1,'Other','policy.example',false)<>'409'::jsonb THEN
  RAISE EXCEPTION 'conflicting historical update replay succeeded';
 END IF;
END;
$$;
RESET ROLE;
UPDATE shopping.site_publishers SET active=false WHERE person_id=992971;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 IF shopping.save_site('a0000000-0000-4000-8000-000000000971',0,
    'b0000000-0000-4000-8000-000000000972',NULL,'Other','other.example',true) IS NOT NULL THEN
  RAISE EXCEPTION 'revoked publisher can publish';
 END IF;
END;
$$;
RESET ROLE;
DO $$
BEGIN
 IF (SELECT count(*) FROM shopping.site_revisions WHERE publisher_id=992971)<>3 OR
    (SELECT count(*) FROM shopping.site_revisions WHERE origin='migration' AND publisher_id IS NULL)<>3 THEN
  RAISE EXCEPTION 'publication history is missing or duplicated';
 END IF;
END;
$$;
ROLLBACK;
