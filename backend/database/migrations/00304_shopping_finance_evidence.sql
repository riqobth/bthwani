-- +goose Up
-- The Shopping owner supplies facts. Finance decides whether a posting is
-- authorized; custody alone never creates a financial entry.
CREATE INDEX shopping_group_finance_events ON fulfillment.shopping_group_events(id DESC)
 WHERE action IN ('confirm_delivery','receive_return');
-- +goose StatementBegin
CREATE FUNCTION shopping.finance_custody_evidence(target_event bigint)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog SET timezone='UTC' AS $$
 SELECT jsonb_build_object(
   'evidenceId',ev.id,'requestId',r.id,'groupId',i.group_id,'itemRevision',i.revision,
   'outcome',i.state,'occurredAt',CASE WHEN i.state='delivered' THEN proof.confirmed_at ELSE ev.recorded_at END,
   'quoteRevision',q.revision,'currency',q.currency,'productMinor',q.product_minor,
   'internationalShipMinor',q.international_ship_minor,'dutiesFeesMinor',q.duties_fees_minor,
   'localDeliveryMinor',q.local_delivery_minor,'purchaseAttemptId',p.id,'hubReceiptId',h.id,
   'settlementState',CASE WHEN i.state='delivered' THEN 'policy_required' ELSE 'not_delivered' END)
 FROM fulfillment.shopping_group_events ev
 JOIN fulfillment.shopping_group_items i ON i.group_id=ev.group_id AND i.request_id=ev.request_id
 JOIN shopping.requests r ON r.id=i.request_id
 JOIN shopping.quotes q ON q.request_id=r.id AND q.revision=r.accepted_quote_revision AND q.accepted_at IS NOT NULL
 JOIN shopping.hub_receipts h ON h.request_id=r.id
 JOIN shopping.confirmed_hub_purchases p ON p.request_id=r.id AND p.id=h.purchase_attempt_id
 LEFT JOIN fulfillment.shopping_group_proofs proof ON proof.group_id=i.group_id AND proof.request_id=r.id
 WHERE ev.id=target_event AND (
   (ev.action='confirm_delivery' AND i.state='delivered' AND proof.confirmed_at IS NOT NULL
     AND proof.confirmed_by=r.customer_person_id)
   OR (ev.action='receive_return' AND i.state='returned' AND ev.condition_note IS NOT NULL))
   AND q.product_minor::numeric+q.international_ship_minor+q.duties_fees_minor+q.local_delivery_minor
       BETWEEN 1 AND 9007199254740991;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.finance_custody_evidence(bigint) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.list_operator_shopping_evidence(subject uuid,before_id bigint DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb; next_id bigint;
BEGIN
 PERFORM 1 FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,o;
 IF NOT FOUND THEN RAISE EXCEPTION 'Finance access denied' USING ERRCODE='42501'; END IF;
 IF before_id IS NOT NULL AND (before_id<1 OR before_id>9007199254740991) THEN
  RAISE EXCEPTION 'Invalid cursor' USING ERRCODE='22023'; END IF;
 WITH candidates AS (
  SELECT e.id,shopping.finance_custody_evidence(e.id) AS evidence
  FROM fulfillment.shopping_group_events e
  WHERE e.action IN ('confirm_delivery','receive_return') AND (before_id IS NULL OR e.id<before_id)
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
REVOKE ALL ON FUNCTION finance.list_operator_shopping_evidence(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.list_operator_shopping_evidence(uuid,bigint) TO scope_runtime;
