-- Owner-approved local synthetic Operator only. Never restore a revoked grant.
DO $$
BEGIN
 IF NOT EXISTS (SELECT FROM operators.operators o JOIN identity.identity_links l ON l.person_id=o.person_id
  WHERE o.person_id=5 AND o.state='active') THEN
  RAISE EXCEPTION 'Synthetic Operator is not active and linked';
 END IF;
 INSERT INTO identity.platform_observability_grants(person_id) VALUES(5) ON CONFLICT DO NOTHING;
END;
$$;
