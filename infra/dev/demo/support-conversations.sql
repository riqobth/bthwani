-- Create one replayable synthetic Customer conversation without changing later decisions.
DO $$
DECLARE
  customer_subject uuid;
  order_id bigint;
  result jsonb;
BEGIN
  IF EXISTS (
    SELECT FROM support.cases
    WHERE customer_id = 7101 AND request_id = '00000000-0000-4000-8000-00000000a302'
  ) THEN
    RETURN;
  END IF;

  SELECT provider_subject INTO STRICT customer_subject
  FROM identity.identity_links WHERE person_id = 7101;
  SELECT id INTO order_id FROM commerce.orders
  WHERE customer_person_id = 7101 ORDER BY id LIMIT 1;
  IF order_id IS NULL THEN
    RAISE EXCEPTION 'Synthetic Customer order is required for the support conversation';
  END IF;

  result := support.create_case(
    customer_subject, order_id, '00000000-0000-4000-8000-00000000a302',
    'مراجعة طلب التجربة المحلية', 'أحتاج متابعة حالة الطلب التجريبي.', NULL
  );
  IF jsonb_typeof(result) IS DISTINCT FROM 'object' OR result->>'id' IS NULL THEN
    RAISE EXCEPTION 'Synthetic support conversation could not be created: %', result;
  END IF;
END;
$$;
