-- Prepare a synthetic active read-only temporary support access grant (#53, #59).
-- Operator (person_id=5) grants read-only account access targeting customer (person_id=7101).
DO $$
DECLARE
 operator_subject uuid;
 res jsonb;
BEGIN
 SELECT l.provider_subject INTO STRICT operator_subject
 FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
 WHERE l.person_id = 5;

 IF NOT EXISTS (SELECT 1 FROM identity.people WHERE id = 7101) THEN
  RAISE EXCEPTION 'Synthetic customer person_id=7101 is missing';
 END IF;

 IF EXISTS (
  SELECT 1 FROM identity.support_temporary_grants
  WHERE request_id = '00000000-0000-4000-8000-00000000a301'
 ) THEN
  RETURN;
 END IF;

 res := identity.grant_support_temporary_access(
  operator_subject,
  '00000000-0000-4000-8000-00000000a301',
  5,
  7101,
  'account',
  7101,
  7200,
  'مراجعة تذكرة دعم محلية للعميل التجريبي'
 );
 IF jsonb_typeof(res) <> 'object' OR res->>'readOnly' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION 'Synthetic support temp access seed failed: %', res;
 END IF;
END;
$$;
