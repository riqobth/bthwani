-- +goose Up
-- A single read snapshot compares the stored balance to same-currency postings.
-- This function cannot repair accounts or certify external funding.
-- +goose StatementBegin
CREATE FUNCTION finance.operator_account_reconciliation(subject uuid, target_account bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object(
      'accountId',a.id,'currency',a.currency,'recordedMinor',a.balance_minor::text,
      'postedMinor',p.posted::text,'differenceMinor',(a.balance_minor::numeric-p.posted)::text,
      'currencyMismatchCount',p.mismatches::text,
      'status',CASE WHEN p.mismatches>0 THEN 'currency_mismatch'
                    WHEN a.balance_minor::numeric<>p.posted THEN 'balance_mismatch' ELSE 'matched' END)
    FROM finance.accounts a
    CROSS JOIN LATERAL (
      SELECT coalesce(sum(x.amount_minor) FILTER (WHERE j.currency=a.currency),0)::numeric AS posted,
             count(*) FILTER (WHERE j.currency<>a.currency) AS mismatches
      FROM finance.postings x JOIN finance.journal_entries j ON j.id=x.entry_id
      WHERE x.account_id=a.id
    ) p
    WHERE a.id=target_account AND EXISTS (
      SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
      WHERE l.provider_subject=subject AND o.state='active'
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_account_reconciliation(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.operator_account_reconciliation(uuid,bigint) TO scope_runtime;

-- +goose Down
-- Reconciliation is read-only. Preserve the function during forward recovery.
