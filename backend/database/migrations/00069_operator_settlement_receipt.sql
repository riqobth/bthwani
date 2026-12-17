-- +goose Up
-- Read the same journal entry as the settlement command, without posting or
-- depending on the latest-100 activity view.
-- +goose StatementBegin
CREATE FUNCTION finance.read_order_settlement(operator_subject uuid,target_order bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object('entryId',e.id,'referenceType',e.reference_type,
                             'referenceId',e.reference_id,'currency',e.currency,'amountMinor',e.amount_minor)
    FROM finance.journal_entries e
    WHERE e.idempotency_key='order_settle:' || target_order::text
      AND e.reference_type='order_settle' AND e.reference_id=target_order
      AND EXISTS (
        SELECT 1 FROM identity.identity_links l
        JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
        WHERE l.provider_subject=operator_subject
      );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_order_settlement(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.read_order_settlement(uuid,bigint) TO scope_runtime;
