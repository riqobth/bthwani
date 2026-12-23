\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (8971),(8972),(8973);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89710000-0000-4000-8000-000000000001',8971),
 ('89720000-0000-4000-8000-000000000001',8972),
 ('89730000-0000-4000-8000-000000000001',8973);
INSERT INTO operators.operators(id,person_id,state) VALUES (8971,8971,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8972,8972,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid:='89710000-0000-4000-8000-000000000001';
 owner_id uuid:='89720000-0000-4000-8000-000000000001';
 stranger uuid:='89730000-0000-4000-8000-000000000001';
 target bigint; result jsonb;
 first_value jsonb:='{"template":"featured","accent":"#2455E6","sections":["bundles","campaigns"]}';
 second_value jsonb:='{"template":"classic","accent":"#FFFFFF"}';
BEGIN
 target:=merchants.create_draft(owner_id,'89720000-0000-4000-8000-000000000002','متجر الاختبار');
 ASSERT target>0;

 ASSERT merchants.public_appearance(target) IS NULL;
 ASSERT merchants.read_appearance(stranger,target,false)='404'::jsonb;
 ASSERT merchants.read_appearance(stranger,target,true)='404'::jsonb;
 ASSERT merchants.read_appearance(owner_id,target,false)->>'revision'='0';
 ASSERT merchants.change_appearance(owner_id,target,false,0,'save','{"template":"featured","accent":"#GGGGGG"}',NULL)='400'::jsonb;
 ASSERT merchants.change_appearance(owner_id,target,false,0,'save','{"template":"unknown","accent":"#2455E6"}',NULL)='400'::jsonb;
 ASSERT merchants.change_appearance(owner_id,target,false,0,'save','{"template":"classic","accent":"#176344","sections":["bundles","bundles"]}',NULL)='400'::jsonb;
 ASSERT merchants.change_appearance(owner_id,target,false,0,'save','{"template":"classic","accent":"#176344","sections":null}',NULL)='400'::jsonb;
 ASSERT merchants.change_appearance(owner_id,target,false,0,'save','{"template":"classic","accent":"#176344","sections":["bundles","campaigns"],"extra":1}',NULL)='400'::jsonb;
 result:=merchants.change_appearance(owner_id,target,false,0,'save',first_value,NULL);
 ASSERT result->>'revision'='1' AND result->'draft'=first_value;
 ASSERT merchants.change_appearance(owner_id,target,false,0,'save',second_value,NULL)='409'::jsonb;
 result:=merchants.change_appearance(owner_id,target,false,1,'submit',NULL,NULL);
 ASSERT result->>'state'='submitted' AND result->>'revision'='2';
 ASSERT merchants.change_appearance(owner_id,target,false,2,'publish',NULL,NULL)='409'::jsonb;
 result:=merchants.change_appearance(op,target,true,2,'publish',NULL,NULL);
 ASSERT result->>'publishedRevision'='3' AND result->'history'='["3"]'::jsonb;
 ASSERT merchants.save_draft(owner_id,target,1,'متجر الاختبار','مدينة','شارع','بقالة','submitted')=2;
 ASSERT merchants.review_submission(op,target,2,'publish','')=3;
 ASSERT merchants.public_appearance(target)=first_value;
 result:=merchants.change_appearance(owner_id,target,false,3,'save',second_value,NULL);
 ASSERT result->>'revision'='4' AND merchants.public_appearance(target)=first_value;
 ASSERT merchants.change_appearance(owner_id,target,false,4,'submit',NULL,NULL)->>'revision'='5';
 ASSERT merchants.change_appearance(op,target,true,5,'return',NULL,NULL)->>'state'='draft';
 ASSERT merchants.change_appearance(owner_id,target,false,6,'submit',NULL,NULL)->>'revision'='7';
 ASSERT merchants.change_appearance(op,target,true,7,'publish',NULL,NULL)->>'publishedRevision'='8';
 ASSERT merchants.public_appearance(target)=second_value;
 ASSERT merchants.change_appearance(op,target,true,8,'restore',NULL,3)->>'publishedRevision'='9';
 ASSERT merchants.public_appearance(target)=first_value;
END;
$$;
ROLLBACK;
