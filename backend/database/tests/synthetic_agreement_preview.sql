\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (93901),(93902),(93903);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('93901000-0000-4000-8000-000000000001',93901),
 ('93902000-0000-4000-8000-000000000001',93902),
 ('93903000-0000-4000-8000-000000000001',93903);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (93902,93902,'active');
INSERT INTO operators.operators(id,person_id,state) VALUES (93903,93903,'active');
DO $$
DECLARE store_id bigint; result jsonb; entries bigint; consents bigint;
BEGIN
 store_id:=merchants.create_draft('93902000-0000-4000-8000-000000000001','93902000-0000-4000-8000-000000000002','متجر اختبار');
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES ('93903000-0000-4000-8000-000000000011',store_id,'YER',4999,'order_total','platform','wallet','truncate_minor',tstzrange(now(),now()+interval '1 day','[)'),'synthetic_preview'),
        ('93903000-0000-4000-8000-000000000012',store_id,'USD',0,'order_total','platform','wallet','truncate_minor',tstzrange(now(),now()+interval '2 days','[)'),'synthetic_preview');
 SELECT count(*) INTO entries FROM finance.journal_entries;
 SELECT count(*) INTO consents FROM finance.agreement_consents;
 ASSERT finance.preview_operator_agreements('93902000-0000-4000-8000-000000000001',store_id,100) IS NULL;
 ASSERT finance.preview_operator_agreements('93903000-0000-4000-8000-000000000001',store_id,-1) IS NULL;
 ASSERT finance.preview_operator_agreements('93903000-0000-4000-8000-000000000001',store_id,9007199254740992) IS NULL;
 ASSERT finance.preview_operator_agreements('93903000-0000-4000-8000-000000000001',-1,100) IS NULL;
 result:=finance.preview_operator_agreements('93903000-0000-4000-8000-000000000001',store_id,9007199254740991);
 ASSERT jsonb_array_length(result)=2;
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(result) x WHERE x->'version'->>'currency'='YER'
    AND (x->>'commissionMinor')::bigint=4502698907445021 AND (x->>'merchantMinor')::bigint=4504500347295970);
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(result) x WHERE x->'version'->>'currency'='USD' AND x->>'commissionMinor'='0');
 result:=finance.preview_operator_agreements('93903000-0000-4000-8000-000000000001',store_id,0);
 ASSERT NOT EXISTS(SELECT FROM jsonb_array_elements(result) x WHERE x->>'commissionMinor'<>'0' OR x->>'merchantMinor'<>'0');
 ASSERT (SELECT count(*) FROM finance.journal_entries)=entries;
 ASSERT (SELECT count(*) FROM finance.agreement_consents)=consents;
 ASSERT has_function_privilege('scope_runtime','finance.preview_operator_agreements(uuid,bigint,bigint)','EXECUTE');
END;
$$;
ROLLBACK;
