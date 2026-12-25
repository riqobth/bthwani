-- name: GetCaptainVehicleAssignmentContext :one
SELECT fulfillment.get_captain_vehicle_assignment_context(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: ListCaptainAssignmentDocuments :one
SELECT fulfillment.list_captain_assignment_documents(sqlc.arg(subject)::uuid,sqlc.narg(vehicle_id)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: SubmitCaptainAssignmentDocument :one
SELECT fulfillment.submit_captain_assignment_document(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.narg(vehicle_id)::bigint,sqlc.narg(identity_revision)::bigint,sqlc.arg(doc_type)::text,
 sqlc.arg(doc_number)::text,sqlc.narg(expires_on)::date,sqlc.arg(expected_revision)::bigint)::jsonb AS result;

-- name: ListCaptainRegisteredVehicleHolds :one
SELECT fulfillment.list_captain_registered_vehicle_holds(sqlc.arg(subject)::uuid,sqlc.arg(vehicle_id)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ListOperatorAssignmentDocuments :one
SELECT fulfillment.list_operator_assignment_documents(sqlc.arg(subject)::uuid,sqlc.narg(captain_id)::bigint,sqlc.narg(vehicle_id)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ReviewAssignmentDocument :one
SELECT fulfillment.review_assignment_document(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(doc_id)::bigint,sqlc.arg(expected_revision)::bigint,sqlc.arg(decision)::text,sqlc.narg(note)::text)::jsonb AS result;

-- name: PlaceRegisteredVehicleHold :one
SELECT fulfillment.place_registered_vehicle_hold(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(vehicle_id)::bigint,sqlc.arg(identity_revision)::bigint,sqlc.arg(reason)::text,sqlc.arg(return_conditions)::text)::jsonb AS result;

-- name: ListOperatorRegisteredVehicleHolds :one
SELECT fulfillment.list_operator_registered_vehicle_holds(sqlc.arg(subject)::uuid,sqlc.arg(vehicle_id)::bigint,sqlc.narg(before_id)::bigint)::jsonb AS result;

-- name: ReleaseRegisteredVehicleHold :one
SELECT fulfillment.release_registered_vehicle_hold(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(hold_id)::bigint,sqlc.arg(expected_revision)::bigint,sqlc.arg(note)::text)::jsonb AS result;

-- name: ReconcileLegacyVehicleHold :one
SELECT fulfillment.reconcile_legacy_vehicle_hold(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(hold_id)::bigint,sqlc.arg(vehicle_id)::bigint,sqlc.arg(identity_revision)::bigint,sqlc.arg(note)::text)::jsonb AS result;

-- name: GetCaptainVehicleServicePolicy :one
SELECT fulfillment.get_captain_vehicle_service_policy(sqlc.arg(subject)::uuid,sqlc.arg(service_name)::text)::jsonb AS result;

-- name: GetOperatorVehicleServicePolicy :one
SELECT fulfillment.get_operator_vehicle_service_policy(sqlc.arg(subject)::uuid,sqlc.arg(service_name)::text)::jsonb AS result;

-- name: PublishVehicleServicePolicy :one
SELECT fulfillment.publish_vehicle_service_policy(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,
 sqlc.arg(service_name)::text,sqlc.arg(expected_version)::bigint,sqlc.arg(rules)::jsonb)::jsonb AS result;

-- name: GetVehicleAssignmentActivation :one
SELECT fulfillment.get_vehicle_assignment_activation(sqlc.arg(subject)::uuid)::jsonb AS result;

-- name: ActivateVehicleAssignment :one
SELECT fulfillment.activate_vehicle_assignment(sqlc.arg(subject)::uuid,sqlc.arg(request_id)::uuid,sqlc.arg(expected_revision)::bigint)::jsonb AS result;

-- name: DeliveryActionWithVehicle :one
SELECT fulfillment.claim_with_vehicle(sqlc.arg(subject)::uuid,sqlc.arg(target_order)::bigint,
 sqlc.arg(expected)::bigint,
 sqlc.arg(vehicle_id)::bigint,sqlc.arg(selection_revision)::bigint,sqlc.arg(identity_revision)::bigint)::bigint AS revision;
