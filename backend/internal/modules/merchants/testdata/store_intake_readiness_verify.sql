BEGIN;
DO $$
DECLARE
 owner uuid:='00000000-0000-4000-8000-000000929002';
 operator_subject uuid:='00000000-0000-4000-8000-000000929003';
 other uuid:='00000000-0000-4000-8000-000000929001';
 result jsonb; changed jsonb;
BEGIN
 result:=merchants.owner_store_intake_readiness(owner,929002);
 IF result->>'storeId' IS DISTINCT FROM '929002' OR result->>'enabled' IS DISTINCT FROM 'true'
  OR result->>'saleable' IS DISTINCT FROM 'true' OR result->>'contactOnly' IS DISTINCT FROM 'false'
  OR result->>'marketplace' IS DISTINCT FROM 'true'
  OR (result->>'orderable')::boolean IS DISTINCT FROM catalog.offer_orderable(929002)
  OR merchants.owner_store_intake_readiness(other,929002) IS NOT NULL
  OR merchants.owner_store_intake_readiness('00000000-0000-4000-8000-000000929004',929002) IS NOT NULL
  OR merchants.owner_store_intake_readiness(owner,929999) IS NOT NULL
 THEN RAISE EXCEPTION 'Readiness authorization or initial facts failed: %',result; END IF;
 changed:=merchants.set_store_business_contact(owner,929002,gen_random_uuid(),0,true,NULL,NULL);
 IF changed->>'contactOnly' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Contact-only setup failed'; END IF;
 result:=merchants.owner_store_intake_readiness(owner,929002);
 IF result->>'contactOnly' IS DISTINCT FROM 'true' OR result->>'orderable' IS DISTINCT FROM 'false'
  OR result->>'enabled' IS DISTINCT FROM 'true' OR catalog.offer_orderable(929002)
 THEN RAISE EXCEPTION 'Contact-only state failed: %',result; END IF;
 PERFORM merchants.set_store_business_contact(owner,929002,gen_random_uuid(),1,false,NULL,NULL);
 PERFORM merchants.set_store_suspension(operator_subject,929002,gen_random_uuid(),0,'suspended','Private review');
 result:=merchants.owner_store_intake_readiness(owner,929002);
 IF result->>'suspended' IS DISTINCT FROM 'true' OR result->>'orderable' IS DISTINCT FROM 'false'
  OR result::text LIKE '%Private review%' OR result ? 'reason'
 THEN RAISE EXCEPTION 'Suspension state or privacy failed: %',result; END IF;
 PERFORM merchants.set_store_suspension(operator_subject,929002,gen_random_uuid(),1,'active','Review completed');
 result:=merchants.owner_store_intake_readiness(owner,929002);
 IF result->>'suspended' IS DISTINCT FROM 'false' THEN RAISE EXCEPTION 'Resume state failed'; END IF;
END $$;
ROLLBACK;
