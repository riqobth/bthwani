\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (8981),(8982),(8983);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89810000-0000-4000-8000-000000000001',8981),
 ('89820000-0000-4000-8000-000000000001',8982),
 ('89830000-0000-4000-8000-000000000001',8983);
INSERT INTO operators.operators(id,person_id,state) VALUES (8981,8981,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8982,8982,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid:='89810000-0000-4000-8000-000000000001';
 merchant uuid:='89820000-0000-4000-8000-000000000001';
 stranger uuid:='89830000-0000-4000-8000-000000000001';
 a jsonb:='{"accent":"#2455E6","personalAllowed":true}';
 b jsonb:='{"accent":"#176344","personalAllowed":false}';
 store jsonb:='{"template":"featured","accent":"#2455E6"}';
 individual jsonb:='{"template":"classic","accent":"#176344"}';
 target bigint; result jsonb;
BEGIN
 ASSERT appearance.change_app(op,'customer',0,'save','{"accent":"#FFFFFF","personalAllowed":false,"font":"cairo"}',NULL)->>'revision'='1';
 ASSERT appearance.change_app(op,'customer',1,'save','{"accent":"#FFFFFF","personalAllowed":false,"font":"unknown"}',NULL)='400'::jsonb;
 ASSERT appearance.public_value('customer')->>'accent'='#B94700';
 ASSERT appearance.app_state(merchant,'merchant')='403'::jsonb;
 ASSERT appearance.change_app(merchant,'customer',0,'save',b,NULL)='403'::jsonb;
 ASSERT appearance.personal_state(stranger)='403'::jsonb;
 ASSERT appearance.change_personal(stranger,0,'#2455E6')='403'::jsonb;
 ASSERT appearance.change_app(op,'customer',1,'save',a,NULL)='400'::jsonb;
 ASSERT appearance.change_app(op,'merchant',0,'save','{"accent":"#GGGGGG","personalAllowed":true}',NULL)='400'::jsonb;
 result:=appearance.change_app(op,'merchant',0,'save',a,NULL);
 ASSERT result->>'revision'='1' AND appearance.public_value('merchant')->>'accent'='#B94700';
 ASSERT appearance.change_app(op,'merchant',0,'publish',NULL,NULL)='409'::jsonb;
 ASSERT appearance.change_app(op,'merchant',1,'publish',NULL,NULL)->>'publishedRevision'='2';
 ASSERT appearance.change_personal(merchant,0,'#176344')->>'effectiveAccent'='#176344';
 ASSERT appearance.change_personal(merchant,0,'#2455E6')='409'::jsonb;
 ASSERT appearance.change_personal(merchant,1,'#GGGGGG')='400'::jsonb;
 ASSERT appearance.change_app(op,'merchant',2,'save',b,NULL)->>'revision'='3';
 ASSERT appearance.change_app(op,'merchant',3,'publish',NULL,NULL)->>'revision'='4';
 ASSERT appearance.personal_state(merchant)->>'effectiveAccent'='#176344';
 ASSERT appearance.change_personal(merchant,1,NULL)='403'::jsonb;
 ASSERT appearance.change_app(op,'merchant',4,'restore',NULL,2)->>'revision'='5';
 ASSERT appearance.change_personal(merchant,1,NULL)->>'effectiveAccent'='#2455E6';
 target:=merchants.create_draft(merchant,'89820000-0000-4000-8000-000000000002','متجر الاختبار');
 ASSERT target>0;
 ASSERT merchants.save_draft(merchant,target,1,'متجر الاختبار','مدينة','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,target,2,'publish','')=3;
 ASSERT merchants.change_appearance(merchant,target,false,0,'save',individual,NULL)->>'revision'='1';
 ASSERT merchants.change_appearance(merchant,target,false,1,'submit',NULL,NULL)->>'revision'='2';
 ASSERT merchants.change_appearance(op,target,true,2,'publish',NULL,NULL)->>'revision'='3';
 ASSERT merchants.public_appearance(target)=individual;
 ASSERT appearance.change_app(op,'stores',0,'save',store,NULL)->>'revision'='1';
 ASSERT merchants.public_appearance(target)=individual;
 ASSERT appearance.change_app(op,'stores',1,'publish',NULL,NULL)->>'revision'='2';
 ASSERT merchants.public_appearance(target)=store;
 ASSERT merchants.read_appearance(merchant,target,false)->'publishedRevision'='null'::jsonb;
 ASSERT merchants.change_appearance(op,target,true,3,'restore',NULL,3)->>'revision'='4';
 ASSERT merchants.public_appearance(target)=individual;
 ASSERT appearance.change_app(op,'stores',2,'restore',NULL,2)->>'revision'='3';
 ASSERT merchants.public_appearance(target)=store;
 ASSERT appearance.change_app(merchant,'stores',3,'restore',NULL,2)='403'::jsonb;
END;
$$;
ROLLBACK;
