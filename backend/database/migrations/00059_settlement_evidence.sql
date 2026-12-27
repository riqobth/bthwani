-- +goose Up
-- Settlement status is owned by Finance and requires matching ledger postings.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.order_settlement_postings_evidence(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 WITH basis AS (
   SELECT o.id,o.currency,o.total_minor,e.id AS entry_id,e.settled_commission_bps AS bps,
     CASE WHEN t.order_id IS NOT NULL THEN t.wallet_minor
       WHEN EXISTS (SELECT FROM finance.order_tenders c WHERE c.order_id=o.id AND c.mode='cash') THEN 0
       ELSE o.total_minor END AS wallet_minor,
     CASE WHEN t.order_id IS NOT NULL THEN t.cash_minor
       WHEN EXISTS (SELECT FROM finance.order_tenders c WHERE c.order_id=o.id AND c.mode='cash') THEN o.total_minor
       ELSE 0 END AS cash_minor
   FROM commerce.orders o JOIN finance.journal_entries e ON e.idempotency_key='order_settle:'||o.id::text
     AND e.reference_type='order_settle' AND e.reference_id=o.id AND e.currency=o.currency AND e.amount_minor=o.total_minor
   JOIN finance.order_commission_terms terms ON terms.order_id=o.id AND terms.commission_bps=e.settled_commission_bps
   LEFT JOIN finance.order_tender_splits t ON t.order_id=o.id
   WHERE o.id=target_order AND (t.order_id IS NULL OR t.currency=o.currency)
     AND e.settled_commission_bps BETWEEN 0 AND 5000

 ), expected AS (
   SELECT *,trunc(total_minor::numeric*bps/10000)::bigint AS fee FROM basis
   WHERE wallet_minor::numeric+cash_minor=total_minor AND wallet_minor>=0 AND cash_minor>=0
 )
 SELECT EXISTS (
   SELECT FROM expected e WHERE
     (SELECT count(*) FROM finance.postings WHERE entry_id=e.entry_id)=
       1+CASE WHEN e.wallet_minor>0 THEN 1 ELSE 0 END
        +CASE WHEN e.fee>0 THEN 1 ELSE 0 END+CASE WHEN e.cash_minor>0 THEN 1 ELSE 0 END
     AND (e.wallet_minor=0 OR EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=-e.wallet_minor AND a.owner_type='platform'
       AND a.owner_id=0 AND a.account_kind='escrow' AND a.currency=e.currency))
     AND (e.cash_minor=0 OR EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=-e.cash_minor AND a.owner_type='platform'
       AND a.owner_id=0 AND a.account_kind='clearing' AND a.currency=e.currency))
     AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=e.total_minor-e.fee AND a.owner_type='merchant'
       AND a.account_kind='available' AND a.currency=e.currency)
     AND (e.fee=0 OR EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
       WHERE p.entry_id=e.entry_id AND p.amount_minor=e.fee AND a.owner_type='platform'
       AND a.owner_id=0 AND a.account_kind='revenue' AND a.currency=e.currency))
 );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.has_verified_order_payment(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT finance.order_payment_source(target_order) IS NOT NULL
    AND finance.order_settlement_postings_evidence(target_order);
$$;
-- +goose StatementEnd
