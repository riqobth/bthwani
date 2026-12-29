-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION finance.store_transfer_obligations(target_store bigint, merchant bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 PERFORM o.id FROM commerce.orders o WHERE o.store_id=target_store ORDER BY o.id FOR SHARE;
 PERFORM c.order_id FROM finance.cod_custody c WHERE c.store_id=target_store ORDER BY c.order_id FOR SHARE;
 PERFORM s.id FROM finance.service_subscriptions s WHERE s.subscriber_kind='store' AND s.subscriber_id=target_store ORDER BY s.id FOR SHARE;
 PERFORM i.id FROM finance.subscription_invoices i JOIN finance.service_subscriptions s ON s.id=i.subscription_id
  WHERE s.subscriber_kind='store' AND s.subscriber_id=target_store ORDER BY i.id FOR SHARE OF i;
 SELECT jsonb_build_object(
  'orders',coalesce((SELECT jsonb_agg(jsonb_build_object('orderId',o.id,'beneficiaryMerchantId',b.merchant_id,
   'status',o.status,'currency',o.currency,'totalMinor',e.total_minor,'revision',o.revision) ORDER BY o.id)
   FROM commerce.orders o JOIN finance.order_beneficiaries b ON b.order_id=o.id
   JOIN commerce.effective_order_economics e ON e.order_id=o.id
   WHERE o.store_id=target_store AND (o.status IN ('pending','accepted','ready') OR
    (o.status='completed' AND NOT EXISTS(SELECT FROM finance.journal_entries j WHERE j.idempotency_key='order_settle:'||o.id::text)))), '[]'::jsonb),
  'cashCustody',coalesce((SELECT jsonb_agg(jsonb_build_object('orderId',c.order_id,'currency',c.currency,
   'amountMinor',c.amount_minor,'status',c.status) ORDER BY c.order_id) FROM finance.cod_custody c
   WHERE c.store_id=target_store AND c.status='collected'),'[]'::jsonb),
  'unpaidInvoices',coalesce((SELECT jsonb_agg(jsonb_build_object('invoiceId',i.id,'currency',i.currency,
   'amountMinor',i.amount_minor,'state',i.invoice_state) ORDER BY i.id)
   FROM finance.subscription_invoices i JOIN finance.service_subscriptions s ON s.id=i.subscription_id
   WHERE s.subscriber_kind='store' AND s.subscriber_id=target_store AND i.invoice_state IN ('open','past_due')),'[]'::jsonb)
 ) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.store_transfer_obligations(target_store bigint, merchant bigint) FROM PUBLIC;
