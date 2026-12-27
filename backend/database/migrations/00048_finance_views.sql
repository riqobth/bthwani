-- +goose Up
CREATE VIEW finance.customer_wallets AS
 SELECT l.provider_subject,
    a.id AS account_id,
    a.currency,
    a.balance_minor
   FROM (finance.accounts a
     JOIN identity.identity_links l ON ((l.person_id = a.owner_id)))
  WHERE ((a.owner_type = 'customer'::text) AND (a.account_kind = 'available'::text));
GRANT SELECT ON TABLE finance.customer_wallets TO scope_runtime;

CREATE VIEW finance.entry_summaries AS
 SELECT id AS entry_id,
    reference_type,
    reference_id,
    currency,
    amount_minor
   FROM finance.journal_entries;
GRANT SELECT ON TABLE finance.entry_summaries TO scope_runtime;

CREATE VIEW finance.merchant_wallets AS
 SELECT l.provider_subject,
    m.id AS merchant_id,
    a.id AS account_id,
    a.currency,
    a.balance_minor
   FROM ((finance.accounts a
     JOIN merchants.merchants m ON (((m.id = a.owner_id) AND (m.state = 'active'::text))))
     JOIN identity.identity_links l ON ((l.person_id = m.person_id)))
  WHERE ((a.owner_type = 'merchant'::text) AND (a.account_kind = 'available'::text));
GRANT SELECT ON TABLE finance.merchant_wallets TO scope_runtime;

CREATE VIEW finance.operator_accounts AS
 SELECT id,
    owner_type,
    owner_id,
    account_kind,
    currency,
    balance_minor
   FROM finance.accounts;
GRANT SELECT ON TABLE finance.operator_accounts TO scope_runtime;

CREATE VIEW finance.operator_store_commissions AS
 SELECT s.id AS store_id,
    s.name AS store_name,
    COALESCE(sc.commission_bps, 500) AS commission_bps
   FROM (merchants.stores s
     LEFT JOIN finance.store_commissions sc ON ((sc.store_id = s.id)));
GRANT SELECT ON TABLE finance.operator_store_commissions TO scope_runtime;

CREATE VIEW finance.operator_unsettled_orders AS
 SELECT o.id AS order_id,
    o.store_id,
    o.currency,
    o.total_minor,
    t.commission_bps
   FROM (commerce.orders o
     LEFT JOIN finance.order_commission_terms t ON ((t.order_id = o.id)))
  WHERE ((o.status = 'completed'::text) AND ((EXISTS ( SELECT
           FROM finance.journal_entries e
          WHERE (e.idempotency_key = ('order_hold:'::text || (o.id)::text)))) OR (EXISTS ( SELECT
           FROM finance.cod_custody c
          WHERE ((c.order_id = o.id) AND ((c.status = 'handed_over'::text) OR (EXISTS ( SELECT
                   FROM finance.order_tenders s
                  WHERE ((s.order_id = o.id) AND (s.mode = 'cash'::text))))))))) AND (NOT (EXISTS ( SELECT
           FROM finance.journal_entries e
          WHERE (e.idempotency_key = ANY (ARRAY[('order_release:'::text || (o.id)::text), ('order_settle:'::text || (o.id)::text)]))))));
GRANT SELECT ON TABLE finance.operator_unsettled_orders TO scope_runtime;

CREATE VIEW finance.synthetic_all_payouts AS
 SELECT p.request_id,
    p.owner_subject,
    'merchant'::text AS role,
    p.merchant_id,
    NULL::bigint AS captain_id,
    p.person_id,
    p.provider,
    p.wallet_ref,
    p.binding_version,
    p.currency,
    p.amount,
    p.hold_entry_id,
    p.created_at
   FROM finance.synthetic_merchant_payouts p
UNION ALL
 SELECT p.request_id,
    p.owner_subject,
    'captain'::text AS role,
    NULL::bigint AS merchant_id,
    p.person_id AS captain_id,
    p.person_id,
    p.provider,
    p.wallet_ref,
    p.binding_version,
    p.currency,
    p.amount,
    p.hold_entry_id,
    p.created_at
   FROM finance.synthetic_captain_payouts p;

CREATE VIEW finance.synthetic_all_payout_receipts AS
 SELECT p.request_id,
    p.owner_subject,
    p.role,
    p.merchant_id,
    p.captain_id,
    p.person_id,
    p.provider,
    p.wallet_ref,
    p.binding_version,
    p.currency,
    p.amount,
    p.hold_entry_id,
    p.created_at,
    r.decision,
    r.reason,
    r.reviewed_at,
    COALESCE(t.status, r.decision, 'pending'::text) AS status,
    COALESCE(t.settlement_entry_id, r.release_entry_id) AS settlement_entry_id
   FROM ((finance.synthetic_all_payouts p
     LEFT JOIN finance.synthetic_payout_reviews r USING (request_id))
     LEFT JOIN finance.synthetic_payout_results t ON (((t.request_id = p.request_id) AND (t.status = ANY (ARRAY['confirmed'::text, 'failed'::text])))));

CREATE VIEW finance.synthetic_merchant_payout_results AS
 SELECT r.request_id,
    r.status,
    r.reviewer_person_id,
    r.settlement_entry_id,
    r.observed_at
   FROM (finance.synthetic_payout_results r
     JOIN finance.synthetic_merchant_payouts p USING (request_id));

CREATE VIEW finance.synthetic_merchant_payout_reviews AS
 SELECT r.request_id,
    r.reviewer_person_id,
    r.decision,
    r.reason,
    r.release_entry_id,
    r.reviewed_at
   FROM (finance.synthetic_payout_reviews r
     JOIN finance.synthetic_merchant_payouts p USING (request_id));

CREATE VIEW finance.synthetic_payout_receipt_data AS
 SELECT p.request_id,
    p.owner_subject,
    p.merchant_id,
    p.person_id,
    p.provider,
    p.wallet_ref,
    p.binding_version,
    p.currency,
    p.amount,
    p.hold_entry_id,
    p.created_at,
    r.decision,
    r.reason,
    r.reviewed_at,
    COALESCE(t.status, r.decision, 'pending'::text) AS status,
    COALESCE(t.settlement_entry_id, r.release_entry_id) AS settlement_entry_id
   FROM ((finance.synthetic_merchant_payouts p
     LEFT JOIN finance.synthetic_payout_reviews r USING (request_id))
     LEFT JOIN finance.synthetic_payout_results t ON (((t.request_id = p.request_id) AND (t.status = ANY (ARRAY['confirmed'::text, 'failed'::text])))));
