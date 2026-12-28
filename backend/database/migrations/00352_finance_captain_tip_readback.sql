-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.list_captain_earnings(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; balances jsonb; receipts jsonb; pending jsonb; tips jsonb;
BEGIN
  SELECT c.person_id INTO actor FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id=l.person_id AND c.active
    WHERE l.provider_subject=subject FOR SHARE OF l,c;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT coalesce(jsonb_agg(jsonb_build_object('currency',q.currency,'confirmedMinor',q.balance_minor,
    'codReservedMinor',finance.cod_reserved_minor(q.id),'availableMinor',q.balance_minor-finance.cod_reserved_minor(q.id))
    ORDER BY q.currency),'[]'::jsonb) INTO balances
    FROM finance.accounts q WHERE q.owner_type='captain' AND q.owner_id=actor AND q.account_kind='earned';
  SELECT coalesce(jsonb_agg(finance.captain_earning_json(q) ORDER BY q.confirmed_at DESC,q.order_id DESC),'[]'::jsonb)
    INTO receipts FROM (SELECT * FROM finance.synthetic_captain_earnings WHERE captain_id=actor
      ORDER BY confirmed_at DESC,order_id DESC LIMIT 100) q;
  SELECT coalesce(jsonb_agg(jsonb_build_object('orderId',q.order_id,'assignmentRevision',q.assignment_revision,
    'currency',p.currency,'amountMinor',p.amount_minor,'policyVersion',p.version) ORDER BY q.order_id DESC),'[]'::jsonb)
    INTO pending FROM (
      SELECT a.* FROM finance.synthetic_captain_pay_assignments a
      JOIN fulfillment.deliveries d ON d.order_id=a.order_id AND d.captain_id=a.captain_id
      JOIN commerce.orders o ON o.id=a.order_id AND o.status IN ('ready','completed')
      WHERE a.captain_id=actor AND NOT EXISTS(SELECT FROM finance.synthetic_captain_earnings e WHERE e.order_id=a.order_id)
      AND d.stage IN ('assigned','authorized','picked_up','delivered')
      AND a.assignment_revision=(SELECT max(b.assignment_revision) FROM finance.synthetic_captain_pay_assignments b WHERE b.order_id=a.order_id)
      ORDER BY a.order_id DESC LIMIT 100
    ) q JOIN finance.synthetic_captain_pay_policies p ON p.version=q.policy_version;
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',q.entry_id,'kind',CASE WHEN q.order_id IS NULL THEN 'ride' ELSE 'delivery' END,
    'targetId',coalesce(q.order_id,q.ride_id),'amountMinor',q.amount_minor,'currency',q.currency,'createdAt',q.created_at)
    ORDER BY q.created_at DESC,q.entry_id DESC),'[]'::jsonb) INTO tips FROM (
      SELECT * FROM finance.captain_tips WHERE captain_id=actor ORDER BY created_at DESC,entry_id DESC LIMIT 100
    ) q;
  RETURN jsonb_build_object('balances',balances,'receipts',receipts,'pending',pending,'tips',tips);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_captain_earnings(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_captain_earnings(subject uuid) TO scope_runtime;
