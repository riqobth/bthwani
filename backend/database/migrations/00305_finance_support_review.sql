-- +goose Up
-- Captured commission terms are preview data and do not determine liability.
-- +goose StatementBegin
CREATE FUNCTION finance.support_review_terms(target_order bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((SELECT jsonb_build_object('source',t.source,'agreementId',t.agreement_version_id)
  FROM finance.order_commission_terms t WHERE t.order_id=target_order),
  jsonb_build_object('source','missing','agreementId',NULL));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.support_review_terms(target_order bigint) FROM PUBLIC;
