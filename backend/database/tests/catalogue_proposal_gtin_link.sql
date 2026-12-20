\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES(8971),(8972);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89710000-0000-4000-8000-000000000001',8971),('89720000-0000-4000-8000-000000000001',8972);
INSERT INTO operators.operators(id,person_id,state) VALUES(8971,8971,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES(8972,8972,'active');
SELECT merchants.create_draft('89720000-0000-4000-8000-000000000001','89720000-0000-4000-8000-000000000002','متجر المطابقة') AS store \gset
SELECT set_config('test.store',:'store',true);
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE op uuid:='89710000-0000-4000-8000-000000000001'; merchant uuid:='89720000-0000-4000-8000-000000000001';
 store_id bigint:=current_setting('test.store')::bigint; j jsonb; proposal bigint; wrong bigint; missing bigint; matching bigint;
BEGIN
 j:=catalog.save_shared_product(op,0,0,'منتج أول','','حبة','{}','00000000000017');
 wrong:=(j->>'variantId')::bigint;
 j:=catalog.save_shared_product(op,0,0,'منتج بلا باركود','','حبة','{}','');
 missing:=(j->>'variantId')::bigint;
 j:=catalog.submit_proposal(merchant,store_id,'89720000-0000-4000-8000-000000000003','shared',
  'منتج مقترح','','حبة','{}','00000000000024');
 proposal:=(j->>'id')::bigint;
 ASSERT proposal>0;
 ASSERT catalog.resolve_proposal(op,proposal,'link',wrong,'')='409'::jsonb;
 ASSERT catalog.resolve_proposal(op,proposal,'link',missing,'')='409'::jsonb;
 ASSERT catalog.proposal_page(merchant,store_id,proposal-1)->0->>'state'='pending';
 j:=catalog.save_shared_product(op,0,0,'منتج مطابق','','حبة','{}','00000000000024');
 matching:=(j->>'variantId')::bigint;
 j:=catalog.resolve_proposal(op,proposal,'link',matching,'');
 ASSERT j->>'state'='approved' AND j->'variant'->>'gtin'='00000000000024';
 ASSERT catalog.resolve_proposal(op,proposal,'link',matching,'')=j;
END;
$$;
ROLLBACK;
