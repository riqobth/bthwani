\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES(8961),(8962);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89610000-0000-4000-8000-000000000001',8961),('89620000-0000-4000-8000-000000000001',8962);
INSERT INTO operators.operators(id,person_id,state) VALUES(8961,8961,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES(8962,8962,'active');
SELECT merchants.create_draft('89620000-0000-4000-8000-000000000001','89620000-0000-4000-8000-000000000002','متجر الصور') AS store \gset
SELECT set_config('test.store',:'store',true);
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE op uuid:='89610000-0000-4000-8000-000000000001'; merchant uuid:='89620000-0000-4000-8000-000000000001';
 store_id bigint:=current_setting('test.store')::bigint; j jsonb; variant bigint; proposal bigint; digest text;
BEGIN
 j:=catalog.submit_proposal(merchant,store_id,'89620000-0000-4000-8000-000000000003','store','منتج صور','','حبة','{}','');
 ASSERT j->'promotionImages'='null'::jsonb;
 j:=catalog.resolve_proposal(op,(j->>'id')::bigint,'create',0,'');
 variant:=(j->'variant'->>'variantId')::bigint;
 ASSERT catalog.set_operator_variant_image(op,variant,'',decode('ffd8ff00000000000000000000000000','hex'))=200;
 digest:=encode(sha256(decode('ffd8ff00000000000000000000000000','hex')),'hex');
 j:=catalog.request_promotion(merchant,store_id,'89620000-0000-4000-8000-000000000004',variant,true);
 proposal:=(j->>'id')::bigint;
 ASSERT j->'promotionImages'=jsonb_build_array(jsonb_build_object('variantId',variant,'digest',digest));
 ASSERT catalog.set_operator_variant_image(op,variant,digest,decode('ffd8ff00000000000000000000000001','hex'))=200;
 ASSERT catalog.proposal_page(merchant,store_id,proposal-1)->0->'promotionImages'=j->'promotionImages';
 ASSERT catalog.resolve_proposal(op,proposal,'create',0,'')='409'::jsonb;
END;
$$;
ROLLBACK;
