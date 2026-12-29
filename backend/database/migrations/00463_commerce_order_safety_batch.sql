-- +goose Up
-- Batch participant reads use the same authorization and projection as the
-- single-order read. A missing or unauthorized order rejects the entire batch.
-- +goose StatementBegin
CREATE FUNCTION commerce.participant_order_safety_batch(subject uuid,targets bigint[]) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE target bigint; item jsonb; items jsonb:='[]'::jsonb;
BEGIN
 IF targets IS NULL OR cardinality(targets) NOT BETWEEN 1 AND 50
  OR EXISTS(SELECT FROM unnest(targets) AS t(id) WHERE id IS NULL OR id NOT BETWEEN 1 AND 9007199254740991)
  OR (SELECT count(DISTINCT id) FROM unnest(targets) AS t(id))<>cardinality(targets)
 THEN RETURN '400'::jsonb; END IF;
 FOREACH target IN ARRAY targets LOOP
  item:=commerce.participant_order_safety(subject,target);
  IF item='404'::jsonb THEN RETURN '404'::jsonb; END IF;
  IF item IS NULL OR jsonb_typeof(item)<>'object' THEN
   RAISE EXCEPTION 'Invalid participant safety projection' USING ERRCODE='23514';
  END IF;
  items:=items||jsonb_build_array(item);
 END LOOP;
 RETURN jsonb_build_object('items',items);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.participant_order_safety_batch(subject uuid,targets bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.participant_order_safety_batch(subject uuid,targets bigint[]) TO scope_runtime;
