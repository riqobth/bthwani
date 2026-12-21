-- +goose Up
-- Compare the immutable journal entry with its actual postings in one snapshot.
-- Amounts are exact decimal strings, including sums larger than bigint.
-- +goose StatementBegin
CREATE FUNCTION finance.operator_entry_reconciliation(subject uuid,target_entry bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('entryId',j.id,'currency',j.currency,
  'debitMinor',p.debits::text,'creditMinor',p.credits::text,'postingCount',p.count::text,
  'currencyMismatchCount',p.mismatches::text,
  'status',CASE WHEN p.mismatches>0 THEN 'currency_mismatch'
                WHEN p.count<2 THEN 'missing_postings'
                WHEN p.debits<>p.credits OR p.debits=0 THEN 'unbalanced' ELSE 'balanced' END)
 FROM finance.journal_entries j
 CROSS JOIN LATERAL (
  SELECT coalesce(sum(-x.amount_minor::numeric) FILTER(WHERE a.currency=j.currency AND x.amount_minor<0),0) AS debits,
   coalesce(sum(x.amount_minor::numeric) FILTER(WHERE a.currency=j.currency AND x.amount_minor>0),0) AS credits,
   count(*) AS count,count(*) FILTER(WHERE a.currency<>j.currency) AS mismatches
  FROM finance.postings x JOIN finance.accounts a ON a.id=x.account_id WHERE x.entry_id=j.id
 ) p
 WHERE j.id=target_entry AND EXISTS(
  SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
  WHERE l.provider_subject=subject AND o.state='active');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.operator_entry_reconciliation(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.operator_entry_reconciliation(uuid,bigint) TO scope_runtime;
-- +goose Down
-- Preserve the read-only reconciliation interface through forward recovery.
