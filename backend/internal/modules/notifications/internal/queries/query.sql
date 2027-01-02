-- name: RegisterAndroid :one
SELECT notifications.register_android(sqlc.arg(subject)::uuid,sqlc.arg(installation)::uuid,
 sqlc.arg(role)::text,sqlc.arg(token)::text)::integer AS status;
-- name: RemoveAndroid :one
SELECT notifications.remove_android(sqlc.arg(subject)::uuid,sqlc.arg(installation)::uuid)::integer AS status;
-- name: ClaimAndroid :many
SELECT q.job_id::bigint AS job_id,q.token::text AS token,q.attempts::integer AS attempts FROM notifications.claim_android(sqlc.arg(lease)::uuid) AS q(job_id,token,attempts);
-- name: FinishAndroid :exec
SELECT notifications.finish_android(sqlc.arg(job)::bigint,sqlc.arg(lease)::uuid,sqlc.arg(token)::text,sqlc.arg(outcome)::text,sqlc.arg(delay_seconds)::integer);
-- name: AuthorizeAndroid :one
SELECT notifications.authorize_android(sqlc.arg(job)::bigint,sqlc.arg(lease)::uuid,sqlc.arg(token)::text)::boolean AS authorized;

-- name: CustomerAddressBell :one
SELECT notifications.customer_address_bell(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: SetCustomerAddressBell :one
SELECT notifications.set_customer_address_bell(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(expected)::bigint,sqlc.arg(mode)::text,sqlc.narg(quiet_start)::integer,sqlc.narg(quiet_end)::integer)::jsonb AS result;

-- name: OfferAlert :one
SELECT notifications.offer_alert(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.narg(desired)::boolean,sqlc.arg(mark_read)::boolean)::jsonb AS result;

-- name: OfferAlertList :one
SELECT notifications.offer_alert_list(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: NextOfferAlertItems :many
SELECT notifications.next_offer_alert_items(sqlc.arg(after_item)::bigint)::bigint AS item_id;

-- name: ReconcileOfferAlert :exec
SELECT notifications.reconcile_offer_alert(sqlc.arg(item_id)::bigint);

-- name: NextOfferAlertEvents :many
SELECT notifications.next_offer_alert_events()::bigint AS event_id;

-- name: ProcessOfferAlertEvent :one
SELECT notifications.process_offer_alert_event(sqlc.arg(event_id)::bigint)::boolean AS processed;

-- name: DeferOfferAlertEvent :exec
SELECT notifications.defer_offer_alert_event(sqlc.arg(event_id)::bigint);

-- name: OfferPriceAlert :one
SELECT notifications.offer_price_alert(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.narg(desired)::boolean,sqlc.arg(mark_read)::boolean)::jsonb AS result;

-- name: OfferPriceAlertList :one
SELECT notifications.offer_price_alert_list(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: CustomerPreferences :one
SELECT notifications.customer_preferences(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: SetCustomerPreferences :one
SELECT notifications.set_customer_preferences(sqlc.arg(subject)::uuid,sqlc.arg(expected)::bigint,
 sqlc.arg(offer_enabled)::boolean,sqlc.arg(marketing_enabled)::boolean)::jsonb AS result;

-- name: StoreOfferFollow :one
SELECT notifications.store_offer_follow(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.narg(desired)::boolean)::jsonb AS result;

-- name: FollowedOfferStores :one
SELECT notifications.followed_offer_stores(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: StoreOfferInbox :one
SELECT notifications.store_offer_inbox(sqlc.arg(subject)::uuid,sqlc.narg(before_item)::bigint)::jsonb AS result;

-- name: ReadStoreOfferMessage :one
SELECT notifications.read_store_offer_message(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: NextStoreOfferEvents :many
SELECT notifications.next_store_offer_events()::bigint AS item_id;

-- name: FanoutStoreOffer :one
SELECT notifications.fanout_store_offer(sqlc.arg(item_id)::bigint)::boolean AS processed;

-- name: DeferStoreOfferEvent :exec
SELECT notifications.defer_store_offer_event(sqlc.arg(item_id)::bigint);

-- name: NextStoreOfferMessages :many
SELECT m.customer_id::bigint AS customer_id,m.item_id::bigint AS item_id
 FROM notifications.next_store_offer_messages() m;

-- name: ProcessStoreOfferMessage :one
SELECT notifications.process_store_offer_message(sqlc.arg(customer_id)::bigint,sqlc.arg(item_id)::bigint)::boolean AS processed;

-- name: DeferStoreOfferMessage :exec
SELECT notifications.defer_store_offer_message(sqlc.arg(customer_id)::bigint,sqlc.arg(item_id)::bigint);

-- name: OwnerReorderAlerts :one
SELECT notifications.owner_reorder_alerts(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ReadReorderAlert :one
SELECT notifications.read_reorder_alert(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(alert_id)::bigint)::jsonb AS result;

-- name: InquiryHistory :one
SELECT notifications.inquiry_history(sqlc.arg(subject)::uuid,sqlc.narg(store_id)::bigint,
 sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: SetBasketReminder :one
SELECT notifications.set_basket_reminder(sqlc.arg(subject)::uuid,sqlc.arg(request_key)::uuid,
 sqlc.arg(consent)::boolean,sqlc.arg(items)::jsonb)::jsonb AS result;

-- name: PendingBasketReminder :one
SELECT notifications.pending_basket_reminder(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: CancelBasketReminder :one
SELECT notifications.cancel_basket_reminder(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: ReconcileBasketReminder :one
SELECT notifications.reconcile_basket_reminder(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(items)::jsonb)::jsonb AS result;

-- name: BasketReminderHistory :one
SELECT notifications.basket_reminder_history(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ReadBasketReminder :one
SELECT notifications.read_basket_reminder(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: ListOrderAttentionNotifications :one
SELECT notifications.order_attention_history(sqlc.arg(subject)::uuid,sqlc.narg(store_id)::bigint,
 sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ReadOrderAttentionNotification :one
SELECT notifications.read_order_attention(sqlc.arg(subject)::uuid,sqlc.narg(store_id)::bigint,
 sqlc.arg(target)::bigint)::jsonb AS result;

-- name: LotExpiryPreference :one
SELECT notifications.lot_expiry_preference(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(expected)::bigint,sqlc.narg(days)::integer,sqlc.arg(writing)::boolean)::jsonb;

-- name: LotExpiryAlerts :one
SELECT notifications.owner_lot_expiry_alerts(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,sqlc.narg(after_id)::uuid)::jsonb;

-- name: ReadLotExpiryAlert :one
SELECT notifications.read_lot_expiry_alert(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
 sqlc.arg(balance_id)::uuid,sqlc.arg(expiry)::date)::jsonb;

-- name: ReservationAttention :one
SELECT notifications.reservation_attention(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint)::jsonb AS result;

-- name: ListReservationEventNotifications :one
SELECT notifications.reservation_event_history(sqlc.arg(subject)::uuid,sqlc.narg(store_id)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ReadReservationEventNotification :one
SELECT notifications.read_reservation_event(sqlc.arg(subject)::uuid,sqlc.narg(store_id)::bigint,sqlc.arg(target)::bigint)::jsonb AS result;
