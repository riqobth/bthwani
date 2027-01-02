-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION shopping.advance_paid_request_revision(req bigint, rev bigint) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog AS $$
BEGIN
 UPDATE shopping.requests SET revision=revision+1,updated_at=clock_timestamp()
 WHERE id=req AND revision=rev AND state='received_hub';
 IF NOT FOUND THEN RAISE EXCEPTION 'Request revision changed' USING ERRCODE='PT409'; END IF;
 RETURN rev+1;
END $$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.advance_paid_request_revision(req bigint, rev bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION shopping.finance_custody_evidence(target_event bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
 SELECT jsonb_build_object(
   'evidenceId',ev.id,'requestId',r.id,'groupId',i.group_id,'itemRevision',i.revision,
   'outcome',i.state,'occurredAt',CASE WHEN i.state='delivered' THEN proof.confirmed_at ELSE ev.recorded_at END,
   'quoteRevision',q.revision,'currency',q.currency,'productMinor',q.product_minor,
   'internationalShipMinor',q.international_ship_minor,'dutiesFeesMinor',q.duties_fees_minor,
   'localDeliveryMinor',q.local_delivery_minor,'purchaseAttemptId',p.id,'hubReceiptId',h.id,
   'settlementState',CASE WHEN i.state='delivered' AND EXISTS(SELECT FROM finance.shopping_settlements s WHERE s.evidence_id=ev.id) THEN 'clearing_recorded' WHEN i.state='delivered' THEN 'policy_required' ELSE 'not_delivered' END)
 FROM fulfillment.shopping_group_events ev
 JOIN fulfillment.shopping_group_items i ON i.group_id=ev.group_id AND i.request_id=ev.request_id
 JOIN shopping.requests r ON r.id=i.request_id
 JOIN shopping.quotes q ON q.request_id=r.id AND q.revision=r.accepted_quote_revision AND q.accepted_at IS NOT NULL
 JOIN shopping.hub_receipts h ON h.request_id=r.id
 JOIN shopping.confirmed_hub_purchases p ON p.request_id=r.id AND p.id=h.purchase_attempt_id
 LEFT JOIN fulfillment.shopping_group_proofs proof ON proof.group_id=i.group_id AND proof.request_id=r.id
 WHERE ev.id=target_event AND (
   (ev.action='confirm_delivery' AND i.state='delivered' AND r.state='delivered' AND proof.confirmed_at IS NOT NULL
     AND proof.confirmed_by=r.customer_person_id)
   OR (ev.action='receive_return' AND i.state='returned' AND ev.condition_note IS NOT NULL))
   AND q.product_minor::numeric+q.international_ship_minor+q.duties_fees_minor+q.local_delivery_minor
       BETWEEN 1 AND 9007199254740991;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.finance_custody_evidence(target_event bigint) FROM PUBLIC;

CREATE OR REPLACE VIEW shopping.request_projection AS
 SELECT id,
    product_url,
    options_text,
    quantity,
    state,
    accepted_quote_revision,
    revision,
    created_at,
    updated_at,
    ( SELECT jsonb_build_object('revision', q.revision, 'currency', q.currency, 'productMinor', q.product_minor, 'internationalShipMinor', q.international_ship_minor, 'dutiesFeesMinor', q.duties_fees_minor, 'localDeliveryMinor', q.local_delivery_minor, 'expiresAt', q.expires_at, 'estimatedDeliveryAt', q.estimated_delivery_at, 'initialMinor', t.initial_minor, 'paidMinor', finance.shopping_paid(r.id,q.revision)) AS jsonb_build_object
           FROM shopping.quotes q JOIN finance.shopping_quote_terms t ON t.quote_id=q.id
          WHERE (q.request_id = r.id)
          ORDER BY q.revision DESC
         LIMIT 1) AS quote,
    ( SELECT jsonb_build_object('serviceAreaId', d.service_area_id, 'serviceAreaName', d.service_area_name, 'cityId', d.city_id, 'cityName', d.city_name) AS jsonb_build_object
           FROM shopping.delivery_destinations d
          WHERE (d.request_id = r.id)) AS destination
   FROM shopping.requests r;
