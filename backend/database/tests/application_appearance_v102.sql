\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (8981),(8982);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89810000-0000-4000-8000-000000000001',8981),
 ('89820000-0000-4000-8000-000000000001',8982);
INSERT INTO operators.operators(id,person_id,state) VALUES (8981,8981,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8982,8982,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid:='89810000-0000-4000-8000-000000000001';
 merchant uuid:='89820000-0000-4000-8000-000000000001';
 value jsonb:='{"accent":"#2455E6","personalAllowed":false}';
BEGIN
 ASSERT appearance.change_app(merchant,'customer',0,'save',value,NULL)='403'::jsonb, 'v102 assertion 17';
 ASSERT appearance.change_app(op,'customer',0,'save',value||'{"font":"cairo"}'::jsonb,NULL)='400'::jsonb, 'v102 assertion 18';
 ASSERT appearance.change_app(op,'customer',0,'save',value,NULL)->>'revision'='1', 'v102 assertion 19';
 ASSERT appearance.change_app(op,'customer',1,'publish',NULL,NULL)->>'publishedRevision'='2', 'v102 assertion 20';
 ASSERT appearance.public_value('customer')=value, 'v102 assertion 21';
 ASSERT appearance.change_app(op,'customer',0,'save',value,NULL)='409'::jsonb, 'v102 assertion 22';
END;
$$;
ROLLBACK;
