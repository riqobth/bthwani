\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (89971),(89972),(89973);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89971000-0000-4000-8000-000000000001',89971),
 ('89972000-0000-4000-8000-000000000001',89972),
 ('89973000-0000-4000-8000-000000000001',89973);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (89971,89971,'active'),(89972,89972,'active');
INSERT INTO operators.operators(id,person_id,state) VALUES (89973,89973,'active');
DO $$
DECLARE
 owner_id uuid:='89971000-0000-4000-8000-000000000001';
 other_id uuid:='89972000-0000-4000-8000-000000000001';
 op_id uuid:='89973000-0000-4000-8000-000000000001';
 target bigint;
 c_fixed jsonb;
 c_pct jsonb;
 c_toggled jsonb;
 v jsonb;
 op_rows jsonb;
BEGIN
 target:=merchants.create_draft(owner_id,'89971000-0000-4000-8000-000000000002','متجر العروض');
 PERFORM merchants.save_draft(owner_id,target,1,'متجر العروض','عدن','شارع','سوبر','submitted');
 PERFORM merchants.review_submission(op_id,target,2,'publish','');

 EXECUTE 'SET LOCAL ROLE scope_runtime';
 -- Unauthorized owner returns NULL
 ASSERT promotions.list_store_coupons(other_id,target) IS NULL;
 ASSERT promotions.create_store_coupon(other_id,target,'HACK10','خصم غير مخول','percent_bps',1000,NULL,0,NULL,true,NULL,NULL) IS NULL;

 -- Create fixed and percent coupons
 c_fixed:=promotions.create_store_coupon(owner_id,target,'save500','خصم ثابت','fixed_minor',500,'YER',1000,10,true,NULL,NULL);
 ASSERT c_fixed->>'code'='SAVE500';
 ASSERT c_fixed->>'fundingSource'='merchant';
 ASSERT (c_fixed->>'revision')::bigint=1;

 c_pct:=promotions.create_store_coupon(owner_id,target,'pct15','خصم 15 بالمئة','percent_bps',1500,NULL,0,NULL,true,NULL,statement_timestamp()+interval '1 day');
 ASSERT c_pct->>'code'='PCT15';

 -- Duplicate code rejected
 BEGIN
  PERFORM promotions.create_store_coupon(owner_id,target,'SAVE500','مكرر','fixed_minor',100,'YER',0,NULL,true,NULL,NULL);
  ASSERT false;
 EXCEPTION WHEN unique_violation THEN NULL;
 END;

 -- Invalid percent > 10000 rejected
 BEGIN
  PERFORM promotions.create_store_coupon(owner_id,target,'BADPCT','نسبة زائدة','percent_bps',10001,NULL,0,NULL,true,NULL,NULL);
  ASSERT false;
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;

 -- Public validation math & checks
 v:=promotions.validate_store_coupon(target,'save500',2000,'YER');
 ASSERT (v->>'valid')::boolean=true AND (v->>'discountMinor')::bigint=500 AND (v->>'finalSubtotalMinor')::bigint=1500;
 v:=promotions.validate_store_coupon(target,'save500',500,'YER');
 ASSERT (v->>'valid')::boolean=false AND v->>'reason'='min_subtotal_not_met';
 v:=promotions.validate_store_coupon(target,'save500',2000,'USD');
 ASSERT (v->>'valid')::boolean=false AND v->>'reason'='currency_mismatch';
 v:=promotions.validate_store_coupon(target,'pct15',2000,'YER');
 ASSERT (v->>'valid')::boolean=true AND (v->>'discountMinor')::bigint=300 AND (v->>'finalSubtotalMinor')::bigint=1700;

 -- Toggle active with optimistic revision
 c_toggled:=promotions.set_store_coupon_active(owner_id,target,(c_fixed->>'id')::bigint,1,false);
 ASSERT (c_toggled->>'active')::boolean=false AND (c_toggled->>'revision')::bigint=2;
 BEGIN
  PERFORM promotions.set_store_coupon_active(owner_id,target,(c_fixed->>'id')::bigint,1,true);
  ASSERT false;
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 v:=promotions.validate_store_coupon(target,'save500',2000,'YER');
 ASSERT (v->>'valid')::boolean=false AND v->>'reason'='inactive';

 -- Operator read-only oversight
 op_rows:=promotions.operator_list_coupons();
 ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(op_rows) r WHERE r->>'code'='SAVE500' AND r->>'storeName'='متجر العروض');
 ASSERT jsonb_array_length(promotions.list_store_coupons(owner_id,target))=2;
END;
$$;
ROLLBACK;
