-- name: CreateParcelRequest :one
SELECT logistics.create_parcel_request(
    sqlc.arg(subject)::uuid,
    sqlc.arg(pickup_area_id)::bigint,
    sqlc.arg(pickup_address)::text,
    sqlc.arg(dropoff_area_id)::bigint,
    sqlc.arg(dropoff_address)::text,
    sqlc.arg(recipient_name)::text,
    sqlc.arg(parcel_description)::text,
    sqlc.narg(request_id)::uuid,
    sqlc.narg(item_type)::text,
    sqlc.narg(size_class)::text,
    sqlc.narg(weight_grams)::int,
    sqlc.arg(fragile)::boolean,
    sqlc.narg(pickup_access_note)::text,
    sqlc.arg(pickup_latitude)::double precision,
    sqlc.arg(pickup_longitude)::double precision,
    sqlc.narg(dropoff_access_note)::text,
    sqlc.arg(dropoff_latitude)::double precision,
    sqlc.arg(dropoff_longitude)::double precision
)::jsonb AS parcel;

-- name: GetParcelSubmission :one
SELECT logistics.get_parcel_submission(sqlc.arg(subject)::uuid, sqlc.arg(request_id)::uuid)::jsonb AS parcel;

-- name: ListCustomerParcels :one
SELECT logistics.list_customer_parcels(sqlc.arg(subject)::uuid)::jsonb AS parcels;

-- name: CancelCustomerParcel :one
SELECT logistics.cancel_customer_parcel(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_id)::bigint,
    sqlc.arg(expected_revision)::bigint
)::jsonb AS parcel;

-- name: OperatorListParcels :one
SELECT logistics.operator_list_parcels()::jsonb AS parcels;

-- name: OperatorUpdateParcel :one
SELECT logistics.operator_update_parcel_expiry(
    sqlc.arg(target_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(next_status)::text,
    sqlc.narg(quote_minor)::bigint,
    sqlc.narg(quote_currency)::text,
    sqlc.arg(operator_note)::text,
    sqlc.narg(quote_expires_at)::timestamptz,
    sqlc.narg(item_type)::text,
    sqlc.narg(size_class)::text,
    sqlc.narg(weight_grams)::integer,
    sqlc.narg(fragile)::boolean
)::jsonb AS parcel;

-- name: CaptainListParcels :one
SELECT logistics.captain_list_parcels(sqlc.arg(subject)::uuid)::jsonb AS parcels;

-- name: CaptainTransitionParcel :one
SELECT logistics.captain_transition_parcel(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(action)::text
)::jsonb AS parcel;

-- name: ApproveCustomerParcelQuote :one
SELECT logistics.approve_customer_parcel_quote(sqlc.arg(subject)::uuid,sqlc.arg(target_id)::bigint,
 sqlc.arg(expected_revision)::bigint)::jsonb AS result;

-- name: CustomerParcelHistory :one
SELECT logistics.customer_parcel_history(sqlc.arg(subject)::uuid,sqlc.narg(before_id)::bigint,sqlc.narg(exact_id)::bigint)::jsonb AS page;

-- name: ConfirmCustomerParcelDelivery :one
SELECT logistics.confirm_customer_parcel_delivery(sqlc.arg(subject)::uuid,sqlc.arg(target_id)::bigint,
 sqlc.arg(expected_revision)::bigint,sqlc.arg(proof)::text)::jsonb AS result;

-- name: CaptainReportParcelException :one
SELECT logistics.captain_report_parcel_exception(
    sqlc.arg(subject)::uuid,
    sqlc.arg(target_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(reason)::text,
    sqlc.arg(note)::text
)::jsonb AS parcel;

-- name: OperatorResolveParcelException :one
SELECT logistics.operator_resolve_parcel_exception(
    sqlc.arg(target_id)::bigint,
    sqlc.arg(expected_revision)::bigint,
    sqlc.arg(next_status)::text,
    sqlc.arg(note)::text
)::jsonb AS parcel;

-- name: GetParcelPolicy :one
SELECT logistics.get_parcel_policy(
    sqlc.arg(subject)::uuid,
    sqlc.arg(is_operator)::boolean
)::jsonb AS policy;

-- name: PublishParcelPolicy :one
SELECT logistics.publish_parcel_policy(
    sqlc.arg(subject)::uuid,
    sqlc.arg(request_id)::uuid,
    sqlc.arg(expected_version)::bigint,
    sqlc.arg(allowed_item_types)::text[],
    sqlc.arg(allowed_size_classes)::text[],
    sqlc.arg(max_weight_grams)::integer,
    sqlc.arg(allow_fragile)::boolean,
    sqlc.arg(return_reasons)::text[]
)::jsonb AS policy;
