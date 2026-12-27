-- +goose Up
-- Verify the source of settlement funds together with the settlement postings.
-- Platform delivery retains cash with the Captain. Historical physical handovers
-- use a separate Captain escrow and clearing transfer.
-- +goose StatementBegin
CREATE FUNCTION finance.cod_source_postings_evidence(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS (
   SELECT FROM finance.cod_custody c
   JOIN commerce.orders o ON o.id=c.order_id AND o.store_id=c.store_id AND o.currency=c.currency
   JOIN finance.journal_entries e ON e.id=c.collect_entry_id AND e.reference_type='cod_collect'
     AND e.reference_id=o.id AND e.currency=o.currency AND e.amount_minor=c.amount_minor
   WHERE c.order_id=target_order AND (
     (o.delivery_source='bthwani' AND c.status='collected'
       AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
         WHERE p.entry_id=e.id AND p.amount_minor=c.amount_minor AND a.owner_type='platform'
           AND a.owner_id=0 AND a.account_kind='clearing' AND a.currency=c.currency)
       AND (SELECT sum(p.amount_minor::numeric) FROM finance.postings p WHERE p.entry_id=e.id)=0
       AND NOT EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
         WHERE p.entry_id=e.id AND NOT (a.currency=c.currency AND
           ((a.owner_type='platform' AND a.owner_id=0 AND a.account_kind='clearing' AND p.amount_minor=c.amount_minor)
             OR (a.owner_type='captain' AND a.owner_id=c.captain_person_id
               AND a.account_kind IN ('available','earned') AND p.amount_minor<0)))))
     OR (o.delivery_source IS DISTINCT FROM 'bthwani' AND c.status='handed_over'
       AND (SELECT count(*) FROM finance.postings WHERE entry_id=e.id)=2
       AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
         WHERE p.entry_id=e.id AND p.amount_minor=-c.amount_minor AND a.owner_type='platform'
           AND a.owner_id=0 AND a.account_kind='clearing' AND a.currency=c.currency)
       AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
         WHERE p.entry_id=e.id AND p.amount_minor=c.amount_minor AND a.owner_type='captain'
           AND a.owner_id=c.captain_person_id AND a.account_kind='escrow' AND a.currency=c.currency)
       AND EXISTS (
         SELECT FROM finance.journal_entries h WHERE h.id=c.handover_entry_id
           AND h.reference_type='cod_handover' AND h.reference_id=o.id AND h.currency=c.currency
           AND h.amount_minor=c.amount_minor
           AND (SELECT count(*) FROM finance.postings WHERE entry_id=h.id)=2
           AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
             WHERE p.entry_id=h.id AND p.amount_minor=-c.amount_minor AND a.owner_type='captain'
               AND a.owner_id=c.captain_person_id AND a.account_kind='escrow' AND a.currency=c.currency)
           AND EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
             WHERE p.entry_id=h.id AND p.amount_minor=c.amount_minor AND a.owner_type='platform'
               AND a.owner_id=0 AND a.account_kind='clearing' AND a.currency=c.currency)
       ))
   )
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.cod_source_postings_evidence(bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.has_verified_order_payment(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT CASE finance.order_payment_source(target_order)
   WHEN 'wallet' THEN finance.wallet_order_transfer_evidence(target_order,false)
   WHEN 'cash' THEN finance.cod_source_postings_evidence(target_order)
   WHEN 'mixed' THEN finance.cod_source_postings_evidence(target_order)
   ELSE false END AND finance.order_settlement_postings_evidence(target_order);
$$;
-- +goose StatementEnd
