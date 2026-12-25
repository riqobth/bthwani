-- +goose Up
-- Apply the action filter before pagination so newer returns cannot hide
-- older deliveries that require a financial policy.
-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_shopping_evidence_filtered(subject uuid,before_id bigint,policy_only boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb; next_id bigint;
BEGIN
 PERFORM 1 FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,o;
 IF NOT FOUND THEN RAISE EXCEPTION 'Finance access denied' USING ERRCODE='42501'; END IF;
 IF policy_only IS NULL OR (before_id IS NOT NULL AND (before_id<1 OR before_id>9007199254740991)) THEN
  RAISE EXCEPTION 'Invalid evidence filter or cursor' USING ERRCODE='22023'; END IF;
 WITH candidates AS (
  SELECT e.id,shopping.finance_custody_evidence(e.id) AS evidence
  FROM fulfillment.shopping_group_events e
  WHERE e.action IN ('confirm_delivery','receive_return') AND (before_id IS NULL OR e.id<before_id)
    AND (NOT policy_only OR e.action='confirm_delivery')
 ), page AS (
  SELECT id,evidence,row_number() OVER (ORDER BY id DESC) AS n
  FROM candidates WHERE evidence IS NOT NULL ORDER BY id DESC LIMIT 51
 )
 SELECT coalesce(jsonb_agg(evidence ORDER BY id DESC) FILTER (WHERE n<=50),'[]'::jsonb),
  CASE WHEN count(*)>50 THEN min(id) FILTER (WHERE n<=50) END
 INTO result,next_id FROM page;
 RETURN jsonb_build_object('items',result,'next',next_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_operator_shopping_evidence_filtered(uuid,bigint,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_operator_shopping_evidence_filtered(uuid,bigint,boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.list_operator_shopping_evidence(subject uuid,before_id bigint DEFAULT NULL)
RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT finance.list_operator_shopping_evidence_filtered(subject,before_id,false);
$$;
-- +goose StatementEnd
