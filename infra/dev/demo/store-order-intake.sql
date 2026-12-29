-- Explicit synthetic scenario. The local runner substitutes the Operator subject.
-- A previously changed Store is left untouched on replay.
DO $$
DECLARE shop bigint; state jsonb;
BEGIN
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 state:=merchants.operator_store_suspension('@operator',shop);
 IF state->>'revision' IS DISTINCT FROM '0' THEN RETURN; END IF;
 state:=merchants.set_store_suspension('@operator',shop,
  '00000000-0000-4000-8000-00000000d042',0,'suspended','مراجعة تشغيلية تجريبية');
 IF state->>'state' IS DISTINCT FROM 'suspended' THEN RAISE EXCEPTION 'Synthetic Store intake suspension failed'; END IF;
END;
$$;
