-- Local synthetic Store integration grants. Never reactivate revoked grants.
DO $$
DECLARE shop bigint; capability text;
BEGIN
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 IF NOT EXISTS(SELECT FROM operators.operators WHERE person_id=5 AND state='active') THEN
  RAISE EXCEPTION 'Synthetic Operator is not active';
 END IF;
 FOREACH capability IN ARRAY ARRAY['credentials_manage','webhooks_manage','diagnostics_read'] LOOP
  INSERT INTO developer.grants(person_id,capability,granted_by) VALUES(5,capability,5)
   ON CONFLICT DO NOTHING;
  INSERT INTO developer.scope_grants(person_id,capability,owner_scope)
   VALUES(5,capability,'store:'||shop::text) ON CONFLICT DO NOTHING;
 END LOOP;
END;
$$;
