\set ON_ERROR_STOP on
BEGIN;
INSERT INTO identity.people(id) VALUES (8991),(8992);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89910000-0000-4000-8000-000000000001',8991),('89920000-0000-4000-8000-000000000001',8992);
INSERT INTO operators.operators(id,person_id,state) VALUES (8991,8991,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8992,8992,'active');
DO $$
DECLARE
 op uuid := '89910000-0000-4000-8000-000000000001';
 merch uuid := '89920000-0000-4000-8000-000000000001';
 store bigint; item bigint; i int; started timestamptz; elapsed numeric; bytes bigint;
BEGIN
 store:=merchants.create_draft(merch,'89920000-0000-4000-8000-000000000002','متجر قياس');
 PERFORM merchants.save_draft(merch,store,1,'متجر قياس','مدينة','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 FOR i IN 1..2000 LOOP
  item:=catalog.create_item(merch,store,md5('gtin-bench-'||i)::uuid,'صنف '||i,'قطعة',500,'YER',10,true);
 END LOOP;
 PERFORM catalog.set_owner_gtin(merch,store,item,'','00000000000017');
 FOR i IN 1..3 LOOP
  started:=clock_timestamp();
  SELECT octet_length(catalog.public_catalogue_with_pickup(store)::text) INTO bytes;
  elapsed:=extract(epoch FROM clock_timestamp()-started)*1000;
  RAISE NOTICE 'full rows=2000 sample=% ms=% bytes=%',i,elapsed,bytes;
  started:=clock_timestamp();
  SELECT octet_length(catalog.public_gtin_catalogue(store,'00000000000017',true)::text) INTO bytes;
  elapsed:=extract(epoch FROM clock_timestamp()-started)*1000;
  RAISE NOTICE 'gtin rows=1 sample=% ms=% bytes=%',i,elapsed,bytes;
 END LOOP;
END $$;
ROLLBACK;
