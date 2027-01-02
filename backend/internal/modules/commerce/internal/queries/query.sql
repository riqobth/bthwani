-- name: CreateOrder :one
SELECT commerce.create_order_with_saved_address(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid, sqlc.arg(item_ids)::bigint[], sqlc.arg(quantities)::integer[],
 sqlc.narg(handover_method)::text, sqlc.narg(service_area_id)::bigint,
 sqlc.narg(delivery_address)::text, sqlc.narg(recipient_name)::text,
 sqlc.narg(delivery_source)::text,sqlc.narg(pickup_branch)::uuid,sqlc.narg(pickup_revision)::bigint,
 sqlc.narg(coupon_code)::text, sqlc.arg(tender)::text, sqlc.arg(risk_confirmed)::boolean,sqlc.narg(latitude)::double precision,sqlc.narg(longitude)::double precision,sqlc.narg(saved_address_id)::bigint)::bigint AS order_id;

-- name: ReadCustomerOrders :many
WITH search AS MATERIALIZED (
    SELECT nullif(btrim(translate(lower(normalize(sqlc.arg(search_text)::text,NFC)),
      'أإآٱ٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹ـًٌٍَُِّْٰ','اااا01234567890123456789')),'') AS value
), page AS MATERIALIZED (
    SELECT CASE WHEN sqlc.arg(search_text)::text='' AND sqlc.arg(handover_method)::text='' THEN
      commerce.customer_order_page_ids(sqlc.arg(provider_subject)::uuid,sqlc.arg(page_state)::text,
        sqlc.narg(before_id)::bigint)
    ELSE ARRAY(
      SELECT candidate.id FROM commerce.customer_orders candidate CROSS JOIN search s
      WHERE candidate.provider_subject=sqlc.arg(provider_subject)::uuid
        AND (sqlc.arg(handover_method)::text='' OR candidate.handover_method::text=sqlc.arg(handover_method)::text)
        AND (sqlc.arg(search_text)::text='' OR s.value IS NOT NULL)
        AND (sqlc.narg(before_id)::bigint IS NULL OR candidate.id<sqlc.narg(before_id)::bigint)
        AND CASE sqlc.arg(page_state)::text
          WHEN 'all' THEN true
          WHEN 'active' THEN candidate.status IN ('pending','accepted','ready')
          WHEN 'past' THEN candidate.status IN ('completed','cancelled','rejected')
          ELSE false END
        AND (sqlc.arg(search_text)::text='' OR candidate.id::text=s.value OR candidate.store_id::text=s.value OR NOT EXISTS (
          SELECT 1 FROM regexp_split_to_table(s.value,'[[:space:]]+') AS term(value)
          WHERE NOT EXISTS (
            SELECT 1 FROM commerce.customer_order_items i
            WHERE i.provider_subject=candidate.provider_subject AND i.order_id=candidate.id
              AND strpos(translate(lower(normalize(i.title,NFC)),
                'أإآٱ٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹ـًٌٍَُِّْٰ','اااا01234567890123456789'),term.value)>0
          )
        ))
      ORDER BY candidate.id DESC LIMIT 21
    ) END::bigint[] AS order_ids
    WHERE sqlc.arg(page_state)::text<>''
)
SELECT o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision, coalesce(o.delivery_status, '')::text AS delivery_status, o.payment_status,
       o.handover_method, o.delivery_service_area_id, o.delivery_city_name, o.delivery_service_area_name,
       o.delivery_address, o.recipient_name, o.delivery_source, o.pickup_location, o.delivery_latitude, o.delivery_longitude, o.assigned_vehicle::jsonb AS assigned_vehicle, CASE WHEN sqlc.arg(include_review)::boolean THEN o.after_delivery_review END::jsonb AS after_delivery_review,
       CASE WHEN sqlc.arg(include_returns)::boolean THEN o.returned_items END::jsonb AS returned_items,
       (SELECT g.gift FROM commerce.customer_order_gifts g WHERE g.provider_subject=o.provider_subject AND g.order_id=o.id)::jsonb AS gift,
       coalesce((SELECT r.request_text FROM commerce.customer_on_way_requests r WHERE r.provider_subject=o.provider_subject AND r.order_id=o.id),'')::text AS on_the_way_request,
       coalesce((SELECT g.receipt_available FROM commerce.customer_order_gifts g WHERE g.provider_subject=o.provider_subject AND g.order_id=o.id),false)::boolean AS gift_receipt_available,
       o.item_removal_pending::boolean AS item_removal_pending,
       commerce.customer_delivery_reschedule_pending(o.provider_subject,o.id)::boolean AS delivery_reschedule_pending,
       promotions.order_redemption_for_customer(o.provider_subject, o.id)::jsonb AS applied_coupon,
       finance.order_tender_for_party(o.provider_subject,o.id,NULL)::jsonb AS payment_split,
       CASE WHEN sqlc.narg(order_id)::bigint IS NOT NULL THEN commerce.customer_order_store_policies(o.provider_subject,o.id) END::jsonb AS store_policies, lines.items
FROM commerce.customer_orders o
CROSS JOIN LATERAL (
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'itemId', item_id, 'title', title, 'unit', unit, 'unitPriceMinor', unit_price_minor,
        'quantity', quantity, 'lineTotalMinor', line_total_minor
    ) || CASE WHEN pack_measurement IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('packMeasurement',pack_measurement) END || CASE WHEN measured_quantity IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('measuredQuantity',measured_quantity) END || CASE WHEN preparation_note IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('preparationNote',preparation_note) END || CASE WHEN catalog_identity_version IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('catalogIdentityVersion',catalog_identity_version) END ORDER BY item_id), '[]'::jsonb)::jsonb AS items
    FROM commerce.customer_order_items
    WHERE provider_subject = o.provider_subject AND order_id = o.id
) lines
WHERE o.provider_subject = sqlc.arg(provider_subject)::uuid
  AND (sqlc.narg(order_id)::bigint IS NULL OR o.id = sqlc.narg(order_id)::bigint)
  AND (sqlc.arg(page_state)::text='' OR o.id=ANY(coalesce((SELECT order_ids FROM page),'{}'::bigint[])))
ORDER BY o.id;

-- name: GetCustomerOrderRequestID :one
SELECT commerce.customer_order_request(sqlc.arg(subject)::uuid, sqlc.arg(request_key)::uuid)::bigint AS order_id;

-- name: CancelCustomerOrder :one
SELECT commerce.cancel_customer_order(sqlc.arg(subject)::uuid, sqlc.arg(target_order)::bigint,
 sqlc.arg(expected)::bigint)::bigint AS revision;

-- name: ReadStoreOrders :many
WITH scope AS MATERIALIZED (
    SELECT commerce.store_order_projection_subject(sqlc.arg(provider_subject)::uuid,sqlc.arg(store_id)::bigint) AS subject
), page AS MATERIALIZED (
    SELECT commerce.store_order_page_ids((SELECT subject FROM scope),sqlc.arg(store_id)::bigint,
           sqlc.arg(page_state)::text,sqlc.narg(before_id)::bigint)::bigint[] AS order_ids
    WHERE sqlc.arg(page_state)::text<>''
)
SELECT o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision, coalesce(o.delivery_status, '')::text AS delivery_status,
       o.handover_method, o.delivery_service_area_id, o.delivery_city_name, o.delivery_service_area_name,
       coalesce(CASE WHEN (SELECT subject FROM scope)=sqlc.arg(provider_subject)::uuid
                     THEN o.delivery_address END,'')::text AS delivery_address,
       coalesce(CASE WHEN (SELECT subject FROM scope)=sqlc.arg(provider_subject)::uuid
                     THEN o.recipient_name END,'')::text AS recipient_name,
       o.delivery_source, o.pickup_location,
       CASE WHEN (SELECT subject FROM scope)=sqlc.arg(provider_subject)::uuid
            THEN o.assigned_vehicle END::jsonb AS assigned_vehicle,
       CASE WHEN sqlc.arg(include_review)::boolean
             AND (SELECT subject FROM scope)=sqlc.arg(provider_subject)::uuid
            THEN o.after_delivery_review END::jsonb AS after_delivery_review,
       CASE WHEN sqlc.arg(include_returns)::boolean
             AND (SELECT subject FROM scope)=sqlc.arg(provider_subject)::uuid
            THEN o.returned_items END::jsonb AS returned_items,
       o.item_removal_pending::boolean AS item_removal_pending,
       CASE WHEN (SELECT subject FROM scope)=sqlc.arg(provider_subject)::uuid
            THEN promotions.order_redemption_for_store(o.provider_subject,o.store_id,o.id) END::jsonb AS applied_coupon,
       CASE WHEN (SELECT subject FROM scope)=sqlc.arg(provider_subject)::uuid
            THEN finance.order_tender_for_party(o.provider_subject,o.id,o.store_id) END::jsonb AS payment_split,
       commerce.store_order_acceptance_ready(o.provider_subject,o.store_id,o.id)::boolean AS acceptance_ready, lines.items
FROM commerce.store_orders o
CROSS JOIN LATERAL (
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'itemId', item_id, 'title', title, 'unit', unit, 'unitPriceMinor', unit_price_minor,
        'quantity', quantity, 'lineTotalMinor', line_total_minor
    ) || CASE WHEN pack_measurement IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('packMeasurement',pack_measurement) END || CASE WHEN measured_quantity IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('measuredQuantity',measured_quantity) END || CASE WHEN preparation_note IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('preparationNote',preparation_note) END || CASE WHEN catalog_identity_version IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('catalogIdentityVersion',catalog_identity_version) END ORDER BY item_id), '[]'::jsonb)::jsonb AS items
    FROM commerce.store_order_items
    WHERE provider_subject = o.provider_subject AND order_id = o.id AND store_id = o.store_id
) lines
WHERE o.provider_subject = (SELECT subject FROM scope)
  AND (sqlc.narg(order_id)::bigint IS NULL OR o.id = sqlc.narg(order_id)::bigint)
  AND o.store_id = sqlc.arg(store_id)::bigint
  AND (sqlc.arg(page_state)::text='' OR o.id=ANY(coalesce((SELECT order_ids FROM page),'{}'::bigint[])))
ORDER BY o.id;

-- name: TransitionStoreOrder :one
SELECT commerce.transition_store_order(sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
 sqlc.arg(target_order)::bigint, sqlc.arg(expected)::bigint, sqlc.arg(action)::text)::bigint AS revision;

-- name: SaveCheckoutAttempt :one
SELECT commerce.save_checkout_attempt(sqlc.arg(subject)::uuid, sqlc.arg(request_key)::uuid, sqlc.arg(reviewed)::jsonb)::bigint AS result;

-- name: GuardCheckoutAttempt :one
SELECT commerce.guard_checkout_attempt(sqlc.arg(subject)::uuid, sqlc.arg(request_key)::uuid, sqlc.arg(reviewed)::jsonb)::bigint AS result;

-- name: CloseCheckoutAttempt :one
SELECT commerce.close_checkout_attempt(sqlc.arg(subject)::uuid, sqlc.arg(request_key)::uuid)::bigint AS result;

-- name: ListCheckoutAttempts :one
SELECT commerce.list_checkout_attempts(sqlc.arg(subject)::uuid)::jsonb AS attempts;

-- name: SaveCheckoutJourneyStore :one
SELECT commerce.save_checkout_journey_store(sqlc.arg(subject)::uuid, sqlc.arg(journey_key)::uuid,
 sqlc.arg(request_key)::uuid, sqlc.arg(reviewed)::jsonb)::bigint AS result;

-- name: ReadCheckoutJourney :one
SELECT commerce.read_checkout_journey(sqlc.arg(subject)::uuid, sqlc.narg(journey_key)::uuid)::jsonb AS journey;

-- name: ListCheckoutJourneys :one
SELECT commerce.list_checkout_journeys(sqlc.arg(subject)::uuid, sqlc.arg(requested_limit)::integer,
 sqlc.narg(before_journey)::uuid)::jsonb AS journeys;


-- name: RequestAfterDeliveryReview :one
SELECT commerce.request_after_delivery_review(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(reason)::text)::jsonb AS review;

-- name: AckAfterDeliveryReview :one
SELECT commerce.ack_after_delivery_review(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_order)::bigint)::jsonb AS review;


-- name: RecordMeasuredReturnInspection :one
SELECT commerce.record_measured_return_inspection(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
  sqlc.arg(target_order)::bigint,sqlc.arg(target_item)::bigint,sqlc.arg(kind)::text,
  sqlc.arg(received_base)::integer,sqlc.arg(action)::text,sqlc.narg(condition)::text)::jsonb AS result;

-- name: RecordReturnInspection :one
SELECT commerce.record_return_inspection(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target_order)::bigint,sqlc.arg(target_item)::bigint,sqlc.arg(action)::text,
 sqlc.narg(units)::integer,sqlc.narg(condition)::text)::jsonb AS record;

-- name: ReadOrderMessages :one
SELECT commerce.read_order_messages(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.narg(target_store)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: SendOrderMessage :one
SELECT commerce.send_order_message(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.narg(target_store)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(message)::text)::jsonb AS result;

-- name: MarkOrderMessagesRead :one
SELECT commerce.mark_order_messages_read(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.narg(target_store)::bigint,sqlc.arg(through_message)::bigint)::integer AS result;

-- name: UnreadOrderMessages :one
SELECT commerce.unread_order_messages(sqlc.arg(subject)::uuid,sqlc.narg(target_store)::bigint,
 sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: OrderMessageNotificationHistory :one
SELECT commerce.order_message_notification_history(sqlc.arg(subject)::uuid,sqlc.narg(target_store)::bigint,
 sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: SendOrderAudio :one
SELECT commerce.send_order_audio(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.narg(target_store)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(media)::text,sqlc.arg(content)::bytea)::jsonb AS result;

-- name: ReadOrderAudio :one
SELECT commerce.read_order_audio(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.narg(target_store)::bigint,sqlc.arg(target_message)::bigint)::jsonb AS result;

-- name: SendOrderDocument :one
SELECT commerce.send_order_document(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.narg(target_store)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(content)::bytea)::jsonb AS result;

-- name: ReadOrderDocument :one
SELECT commerce.read_order_document(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.narg(target_store)::bigint,sqlc.arg(target_message)::bigint)::jsonb AS result;

-- name: StoreOrderActivity :one
SELECT commerce.store_order_activity(commerce.store_order_projection_subject(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint),sqlc.arg(store_id)::bigint)::jsonb AS activity;

-- name: StorePerformance :one
SELECT commerce.store_performance(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.arg(window_days)::integer)::jsonb AS performance;

-- name: OperatorPlatformAnalytics :one
SELECT commerce.operator_platform_analytics(sqlc.arg(window_days)::integer)::jsonb AS analytics;

-- name: OperatorOrderMonitor :many
SELECT (jsonb_build_object(
 'id',m.id,'storeId',m.store_id,'storeName',m.store_name,'status',m.status,
 'currency',m.currency,'totalMinor',m.total_minor,'revision',m.revision::text,'createdAt',m.created_at
) || jsonb_strip_nulls(jsonb_build_object(
 'handoverMethod',m.handover_method,'deliverySource',m.delivery_source,
 'deliveryStage',m.delivery_stage,'captainId',m.captain_id,'paymentStatus',p.payment_status,
 'paymentSplit',CASE WHEN sqlc.arg(include_mixed)::boolean THEN finance.order_tender_for_party(sqlc.arg(operator_subject)::uuid,m.id,NULL) END
)))::jsonb AS document
FROM commerce.operator_order_monitor m
LEFT JOIN commerce.customer_orders p ON p.id=m.id
WHERE (sqlc.narg(before_id)::bigint IS NULL OR m.id<sqlc.narg(before_id)::bigint)
 AND (sqlc.narg(order_id)::bigint IS NULL OR m.id=sqlc.narg(order_id)::bigint)
 AND (sqlc.narg(store_id)::bigint IS NULL OR m.store_id=sqlc.narg(store_id)::bigint)
 AND (sqlc.narg(order_status)::text IS NULL OR m.status=sqlc.narg(order_status)::text)
 AND (sqlc.narg(delivery_stage)::text IS NULL OR
      (m.handover_method='delivery' AND (sqlc.narg(delivery_stage)::text='all' OR coalesce(m.delivery_stage,'unassigned')=sqlc.narg(delivery_stage)::text)))
ORDER BY m.id DESC LIMIT 21;

-- name: OperatorOrderItems :one
SELECT o.id, coalesce((
 SELECT jsonb_agg(jsonb_build_object('itemId',i.item_id,'title',i.title,'unit',i.unit,
  'unitPriceMinor',i.unit_price_minor,'quantity',i.quantity,'lineTotalMinor',i.line_total_minor) ||
  CASE WHEN i.pack_measurement IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('packMeasurement',i.pack_measurement) END || CASE WHEN i.measured_quantity IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('measuredQuantity',i.measured_quantity) END ORDER BY i.item_id)
 FROM (SELECT * FROM commerce.operator_order_items WHERE order_id=o.id ORDER BY item_id LIMIT 51) i
),'[]'::jsonb)::jsonb AS items
FROM commerce.operator_order_monitor o WHERE o.id=sqlc.arg(order_id)::bigint;

-- name: CustomerOrderQualification :one
SELECT commerce.customer_order_qualification(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: StoreOrderAttention :one
SELECT commerce.store_order_attention(commerce.store_order_projection_subject(sqlc.arg(provider_subject)::uuid,sqlc.arg(store_id)::bigint),sqlc.arg(store_id)::bigint)::jsonb AS attention;

-- name: StoreOrderSummary :one
WITH scope AS MATERIALIZED (SELECT commerce.store_order_projection_subject(sqlc.arg(provider_subject)::uuid,sqlc.arg(store_id)::bigint) AS subject)
SELECT jsonb_build_object('storeId',a.store_id,'asOf',statement_timestamp(),
 'pending',counts.pending,'accepted',counts.accepted,'ready',counts.ready)::jsonb AS summary
FROM merchants.owner_availability a
CROSS JOIN LATERAL (
 SELECT count(*) FILTER (WHERE status='pending') AS pending,
        count(*) FILTER (WHERE status='accepted') AS accepted,
        count(*) FILTER (WHERE status='ready') AS ready
 FROM commerce.store_orders o
 WHERE o.provider_subject=a.provider_subject AND o.store_id=a.store_id
  AND o.status IN ('pending','accepted','ready')
) counts
WHERE a.provider_subject=(SELECT subject FROM scope) AND a.store_id=sqlc.arg(store_id)::bigint;

-- name: CreateMeasuredPickupOrder :one
SELECT commerce.create_measured_pickup_order(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(target_item)::bigint,sqlc.arg(kind)::text,
 sqlc.arg(requested_base)::integer,sqlc.arg(expected_revision)::bigint,sqlc.arg(expected_rate)::bigint,
 sqlc.arg(expected_currency)::text,sqlc.narg(pickup_branch)::uuid,sqlc.narg(pickup_revision)::bigint,
 sqlc.narg(central_pickup)::jsonb)::bigint AS result;

-- name: CreateMixedOrder :one
SELECT commerce.create_order_with_mixed_tender(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(item_ids)::bigint[],sqlc.arg(quantities)::integer[],
 sqlc.narg(handover_method)::text,sqlc.narg(service_area_id)::bigint,sqlc.narg(delivery_address)::text,
 sqlc.narg(recipient_name)::text,sqlc.narg(delivery_source)::text,sqlc.narg(pickup_branch)::uuid,
 sqlc.narg(pickup_revision)::bigint,sqlc.narg(coupon_code)::text,sqlc.arg(risk_confirmed)::boolean,
 sqlc.narg(latitude)::double precision,sqlc.narg(longitude)::double precision,
 sqlc.narg(saved_address_id)::bigint,sqlc.arg(wallet_minor)::bigint)::bigint AS order_id;

-- name: OperatorExpiredOfferAttention :one
WITH candidates AS (
 SELECT m.id,m.store_id,m.store_name,m.created_at
 FROM commerce.operator_order_monitor m
 WHERE m.status='ready' AND m.handover_method='delivery' AND m.delivery_stage='expired'
 ORDER BY m.created_at,m.id LIMIT 6
), ranked AS (
 SELECT *,row_number() OVER (ORDER BY created_at,id) AS n FROM candidates
)
SELECT jsonb_build_object('asOf',statement_timestamp(),
 'items',coalesce(jsonb_agg(jsonb_build_object('id',id,'storeId',store_id,
  'storeName',store_name,'createdAt',created_at) ORDER BY created_at,id) FILTER (WHERE n<=5),'[]'::jsonb),
 'more',count(*)>5)::jsonb AS attention FROM ranked;

-- name: CreateStoreDraftOrder :one
SELECT commerce.create_store_draft_order(
    sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
    sqlc.arg(item_ids)::bigint[], sqlc.arg(quantities)::integer[],
    sqlc.narg(note)::text, sqlc.arg(ttl_hours)::integer
)::jsonb AS result;

-- name: ListStoreDraftOrders :one
SELECT commerce.list_store_draft_orders(
    sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint
)::jsonb AS result;

-- name: CancelStoreDraftOrder :one
SELECT commerce.cancel_store_draft_order(
    sqlc.arg(subject)::uuid, sqlc.arg(target_store)::bigint,
    sqlc.arg(draft_id)::bigint, sqlc.arg(expected_revision)::bigint
)::jsonb AS result;

-- name: GetDraftOrderByToken :one
SELECT commerce.get_draft_order_by_token(sqlc.arg(token)::uuid)::jsonb AS result;

-- name: BindReviewedDraft :one
SELECT commerce.bind_reviewed_draft(sqlc.arg(subject)::uuid, sqlc.arg(token)::uuid,
 sqlc.arg(request_key)::uuid, sqlc.arg(reviewed)::jsonb, sqlc.narg(target_order)::bigint)::bigint AS result;

-- name: InquiryPage :one
SELECT commerce.inquiry_page(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.narg(target_inquiry)::bigint,sqlc.arg(merchant)::boolean,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: SendInquiry :one
SELECT commerce.send_inquiry(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.narg(target_inquiry)::bigint,sqlc.arg(merchant)::boolean,sqlc.arg(request_key)::uuid,
 sqlc.arg(message)::text,sqlc.narg(item)::bigint)::jsonb AS result;

-- name: MarkInquiryRead :one
SELECT commerce.mark_inquiry_read(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.narg(target_inquiry)::bigint,sqlc.arg(merchant)::boolean,sqlc.arg(through_message)::bigint)::integer AS result;

-- name: StoreConversations :one
SELECT commerce.store_conversations(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: SendInquiryAttachment :one
SELECT commerce.send_inquiry_attachment(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.narg(target_inquiry)::bigint,sqlc.arg(merchant)::boolean,sqlc.arg(request_key)::uuid,
 sqlc.arg(media)::text,sqlc.arg(content)::bytea,sqlc.narg(item)::bigint)::jsonb AS result;

-- name: ReadInquiryAttachment :one
SELECT commerce.read_inquiry_attachment(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.narg(target_inquiry)::bigint,sqlc.arg(merchant)::boolean,sqlc.arg(target_message)::bigint,
 sqlc.arg(media)::text)::jsonb AS result;

-- name: SendOrderVisual :one
SELECT commerce.send_order_visual(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.narg(target_store)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(media)::text,sqlc.arg(content)::bytea,
 sqlc.arg(input_digest)::bytea)::jsonb AS result;

-- name: SendInquiryVisual :one
SELECT commerce.send_inquiry_visual(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.narg(target_inquiry)::bigint,sqlc.arg(merchant)::boolean,sqlc.arg(request_key)::uuid,
 sqlc.arg(media)::text,sqlc.arg(content)::bytea,sqlc.arg(input_digest)::bytea,sqlc.narg(item)::bigint)::jsonb AS result;

-- name: ReadOrderVisual :one
SELECT commerce.read_order_visual(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.narg(target_store)::bigint,sqlc.arg(target_message)::bigint,sqlc.arg(kind)::text)::jsonb AS result;

-- name: ReadInquiryVisual :one
SELECT commerce.read_inquiry_visual(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.narg(target_inquiry)::bigint,sqlc.arg(merchant)::boolean,sqlc.arg(target_message)::bigint,
 sqlc.arg(kind)::text)::jsonb AS result;

-- name: GetOperatorOrderAttentionPolicy :one
SELECT commerce.operator_order_attention_policy(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: PublishOperatorOrderAttentionPolicy :one
SELECT commerce.publish_order_attention_policy(sqlc.arg(subject)::uuid,sqlc.arg(request_key)::uuid,
 sqlc.arg(expected_version)::bigint,sqlc.arg(reminder_seconds)::integer,
 sqlc.arg(accept_escalation_seconds)::integer,sqlc.arg(pickup_escalation_seconds)::integer)::jsonb AS result;

-- name: GetOperatorOrderAttentionStatus :one
SELECT commerce.operator_order_attention_status(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: GetOperatorCancellationPolicy :one
SELECT commerce.operator_cancellation_policy(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: PublishOperatorCancellationPolicy :one
SELECT commerce.publish_cancellation_policy(sqlc.arg(subject)::uuid,sqlc.arg(request_key)::uuid,
 sqlc.arg(expected_version)::bigint,sqlc.arg(customer_pending)::boolean,sqlc.arg(customer_accepted)::boolean,
 sqlc.arg(customer_ready)::boolean,sqlc.arg(merchant_reject_pending)::boolean)::jsonb AS result;

-- name: OrderCancellationPreview :one
SELECT commerce.order_cancellation_preview(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.narg(target_store)::bigint)::jsonb AS result;

-- name: ReadOrderItemRemoval :one
SELECT commerce.read_order_item_removal(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.narg(target_store)::bigint)::jsonb AS result;

-- name: ProposeOrderItemRemoval :one
SELECT commerce.propose_order_item_removal(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target)::bigint,sqlc.arg(expected)::bigint,sqlc.arg(request_key)::uuid,
 sqlc.arg(items)::bigint[],sqlc.arg(reason)::text)::jsonb AS result;

-- name: DecideOrderItemRemoval :one
SELECT commerce.decide_order_item_removal(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(proposal)::uuid,sqlc.arg(expected)::bigint,sqlc.arg(request_key)::uuid,
 sqlc.arg(accept)::boolean)::jsonb AS result;

-- name: BindOrderPreparationNotes :one
SELECT commerce.bind_order_preparation_notes(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(reviewed)::jsonb)::bigint AS result;

-- name: OrderStorePreparationEstimate :one
SELECT commerce.read_order_store_preparation_estimate(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: ParticipantOrderSafety :one
SELECT commerce.participant_order_safety(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: OperatorOrderSafety :one
SELECT commerce.operator_order_safety(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: CommandOrderSafety :one
SELECT commerce.command_order_safety(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(expected)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(action)::text,sqlc.arg(reason)::text)::jsonb AS result;

-- name: ParticipantOrderSafetyBatch :one
SELECT commerce.participant_order_safety_batch(sqlc.arg(subject)::uuid,sqlc.arg(targets)::bigint[])::jsonb AS result;

-- name: ReadStoreCustodyReturn :one
SELECT fulfillment.read_store_custody_return(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.narg(target_store)::bigint)::jsonb AS result;

-- name: CommandStoreCustodyReturn :one
SELECT fulfillment.command_store_custody_return(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.narg(target_store)::bigint,sqlc.arg(expected)::bigint,sqlc.arg(request_key)::uuid,
 sqlc.arg(action)::text,sqlc.arg(reason)::text)::jsonb AS result;

-- name: GetCustomerDeliveryTracking :one
SELECT commerce.read_delivery_tracking(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb;

-- name: ChangeCustomerDeliveryTracking :one
SELECT commerce.change_delivery_tracking(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(expected)::bigint,sqlc.narg(hash)::text)::jsonb;

-- name: ReadPublicDeliveryTracking :one
SELECT commerce.public_delivery_tracking(sqlc.arg(hash)::text)::jsonb;

-- name: ReadOrderDeliveryReschedule :one
SELECT commerce.read_order_delivery_reschedule(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.narg(target_store)::bigint)::jsonb AS result;

-- name: ProposeOrderDeliveryReschedule :one
SELECT commerce.propose_order_delivery_reschedule(sqlc.arg(subject)::uuid,sqlc.arg(target_store)::bigint,
 sqlc.arg(target)::bigint,sqlc.arg(expected)::bigint,sqlc.arg(request_key)::uuid,
 sqlc.arg(proposed_start)::timestamptz,sqlc.arg(proposed_end)::timestamptz,
 sqlc.arg(fee_delta_minor)::bigint,sqlc.arg(reason)::text)::jsonb AS result;

-- name: CoordinateOrderDeliveryReschedule :one
SELECT commerce.coordinate_order_delivery_reschedule(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.narg(target_store)::bigint,sqlc.arg(proposal)::uuid,sqlc.arg(expected)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(confirmed)::boolean,sqlc.narg(note)::text)::jsonb AS result;

-- name: DecideOrderDeliveryReschedule :one
SELECT commerce.decide_order_delivery_reschedule(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(proposal)::uuid,sqlc.arg(expected)::bigint,sqlc.arg(request_key)::uuid,
 sqlc.arg(accept)::boolean,sqlc.arg(accept_fee_delta)::boolean)::jsonb AS result;

-- name: CanReadStoreOrders :one
SELECT (commerce.store_order_projection_subject(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint) IS NOT NULL)::boolean AS allowed;

-- name: ReadIntegrationStoreOrders :one
SELECT commerce.read_integration_store_orders(sqlc.arg(target_store)::bigint)::jsonb AS result;

-- name: BindOrderGift :one
SELECT commerce.bind_order_gift(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(reviewed)::jsonb)::bigint AS result;

-- name: GetOperatorOrderCancellationPolicy :one
SELECT commerce.operator_order_cancellation_policy(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: BindOrderOnWayRequest :one
SELECT commerce.bind_order_on_way_request(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(reviewed)::jsonb)::bigint AS result;
