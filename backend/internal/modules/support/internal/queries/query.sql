-- name: CreateCase :one
SELECT support.create_case(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,sqlc.arg(request_key)::uuid,
 sqlc.arg(title)::text,sqlc.arg(message)::text,sqlc.narg(item)::bigint)::jsonb AS result;
-- name: CreateRideCase :one
SELECT support.create_ride_case(sqlc.arg(subject)::uuid,sqlc.arg(target_ride)::bigint,sqlc.arg(request_key)::uuid,
 sqlc.arg(title)::text,sqlc.arg(message)::text)::jsonb AS result;
-- name: ListCustomerCases :one
SELECT support.customer_cases(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint,sqlc.narg(target_order)::bigint)::jsonb AS result;
-- name: ReadCase :one
SELECT support.read_case(sqlc.arg(subject)::uuid,sqlc.arg(as_operator)::boolean,sqlc.arg(target)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;
-- name: ReplyCase :one
SELECT support.reply(sqlc.arg(subject)::uuid,sqlc.arg(as_operator)::boolean,sqlc.arg(target)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(message)::text)::jsonb AS result;
-- name: ResolveCase :one
SELECT support.resolve(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(explanation)::text)::jsonb AS result;

-- name: ReadNotes :one
SELECT support.read_notes(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;
-- name: AddNote :one
SELECT support.add_note(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(message)::text)::jsonb AS result;

-- name: UnreadNotifications :one
SELECT support.unread_notifications(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;
-- name: ReadNotification :one
SELECT support.read_notification(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::integer AS result;

-- name: NotificationHistory :one
SELECT support.notification_history(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: OperatorQueue :one
SELECT support.operator_queue(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint,sqlc.arg(filter_state)::text)::jsonb AS result;

-- name: ReadEscalation :one
SELECT support.read_escalation(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;
-- name: Escalate :one
SELECT support.escalate(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(request_key)::uuid,sqlc.arg(reason)::text)::jsonb AS result;

-- name: OperatorOrderQueue :one
SELECT support.operator_order_queue(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint,
 sqlc.arg(target_order)::bigint,sqlc.arg(filter_state)::text)::jsonb AS result;

-- name: ContactDeliveryArrival :one
SELECT support.contact_delivery_arrival(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(request_id)::uuid,sqlc.arg(message)::text)::jsonb AS result;

-- name: ReadResponsibility :one
SELECT support.read_responsibility(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(before_revision)::bigint)::jsonb AS result;
-- name: WriteResponsibility :one
SELECT support.write_responsibility(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(request_key)::uuid,
 sqlc.arg(expected)::bigint,sqlc.arg(version)::text,sqlc.arg(proposal)::text,sqlc.arg(reason)::text,sqlc.arg(referred)::boolean)::jsonb AS result;
-- name: ResponsibilityQueue :one
SELECT support.responsibility_queue(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: CreateProductReport :one
SELECT support.create_product_report(sqlc.arg(subject)::uuid,sqlc.arg(offer)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(version)::text,sqlc.arg(message)::text)::jsonb AS result;

-- name: PrepareProductReport :one
SELECT support.prepare_product_report(sqlc.arg(subject)::uuid,sqlc.arg(offer)::bigint)::jsonb AS result;

-- name: ProductReportByRequest :one
SELECT support.product_report_by_request(sqlc.arg(subject)::uuid,sqlc.arg(request_key)::uuid)::jsonb AS result;

-- name: SubmitCaptainAppeal :one
SELECT support.submit_captain_appeal(
    sqlc.arg(subject)::uuid,
    sqlc.arg(request_key)::uuid,
    sqlc.arg(target_type)::text,
    sqlc.arg(target_ref)::text,
    sqlc.arg(original_decision)::text,
    sqlc.arg(reason)::text
)::jsonb AS result;

-- name: ListCaptainAppeals :one
SELECT support.list_captain_appeals(sqlc.arg(subject)::uuid, sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: OperatorListCaptainAppeals :one
SELECT support.operator_list_captain_appeals(
    sqlc.arg(subject)::uuid,
    sqlc.narg(before_id)::bigint,
    sqlc.narg(filter_state)::text
)::jsonb AS result;

-- name: OperatorReviewCaptainAppeal :one
SELECT support.operator_review_captain_appeal(
    sqlc.arg(subject)::uuid,
    sqlc.arg(appeal_id)::bigint,
    sqlc.arg(next_state)::text,
    sqlc.narg(outcome_note)::text
)::jsonb AS result;

-- name: ListOrderAttentionEscalations :one
SELECT support.order_attention_queue(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint,
 sqlc.arg(filter_state)::text)::jsonb AS result;

-- name: ReadOrderAttentionEscalation :one
SELECT support.read_order_attention(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: ResolveOrderAttentionEscalation :one
SELECT support.resolve_order_attention(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(reason)::text)::jsonb AS result;

-- name: ListOrderSafety :one
SELECT support.order_safety_queue(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint,sqlc.arg(filter_state)::text)::jsonb AS result;

-- name: ResolveOrderSafety :one
SELECT support.resolve_order_safety(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,
 sqlc.arg(request_key)::uuid,sqlc.arg(reason)::text)::jsonb AS result;

-- name: ReadOrderSafety :one
SELECT support.read_order_safety(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint)::jsonb AS result;

-- name: RideCaseByRequest :one
SELECT support.ride_case_by_request(sqlc.arg(subject)::uuid,sqlc.arg(request_key)::uuid)::jsonb AS result;

-- name: CreateCaptainRideCase :one
SELECT support.create_captain_ride_case(sqlc.arg(subject)::uuid,sqlc.arg(ride)::bigint,sqlc.arg(request_key)::uuid,
 sqlc.arg(title)::text,sqlc.arg(message)::text)::jsonb AS result;

-- name: ListCaptainRideCases :one
SELECT support.captain_ride_cases(sqlc.arg(subject)::uuid,sqlc.narg(ride)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ReadCaptainRideCase :one
SELECT support.read_captain_ride_case(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ReplyCaptainRideCase :one
SELECT support.reply_captain_ride_case(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(request_key)::uuid,
 sqlc.arg(message)::text)::jsonb AS result;

-- name: CaptainRideCaseByRequest :one
SELECT support.captain_ride_case_by_request(sqlc.arg(subject)::uuid,sqlc.arg(request_key)::uuid)::jsonb AS result;

-- name: CaptainRideReplyByRequest :one
SELECT support.captain_ride_reply_by_request(sqlc.arg(subject)::uuid,sqlc.arg(target)::bigint,sqlc.arg(request_key)::uuid)::jsonb AS result;

-- name: OperatorServiceQueue :one
SELECT support.operator_service_queue(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint,
 sqlc.arg(filter_state)::text,sqlc.arg(service)::text)::jsonb AS result;
