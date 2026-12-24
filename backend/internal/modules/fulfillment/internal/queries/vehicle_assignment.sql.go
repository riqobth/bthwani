package queries

import (
	"context"

	"github.com/jackc/pgx/v5/pgtype"
)

const getCaptainVehicleAssignmentContext = `-- name: GetCaptainVehicleAssignmentContext :one
SELECT fulfillment.get_captain_vehicle_assignment_context($1::uuid)::jsonb AS result
`

func (q *Queries) GetCaptainVehicleAssignmentContext(ctx context.Context, subject pgtype.UUID) ([]byte, error) {
	row := q.db.QueryRow(ctx, getCaptainVehicleAssignmentContext, subject)
	var result []byte
	err := row.Scan(&result)
	return result, err
}

const listCaptainAssignmentDocuments = `-- name: ListCaptainAssignmentDocuments :one
SELECT fulfillment.list_captain_assignment_documents($1::uuid,$2::bigint,$3::bigint)::jsonb AS result
`

type ListCaptainAssignmentDocumentsParams struct {
	Subject   pgtype.UUID
	VehicleID pgtype.Int8
	BeforeID  pgtype.Int8
}

func (q *Queries) ListCaptainAssignmentDocuments(ctx context.Context, arg ListCaptainAssignmentDocumentsParams) ([]byte, error) {
	row := q.db.QueryRow(ctx, listCaptainAssignmentDocuments, arg.Subject, arg.VehicleID, arg.BeforeID)
	var result []byte
	err := row.Scan(&result)
	return result, err
}

const submitCaptainAssignmentDocument = `-- name: SubmitCaptainAssignmentDocument :one
SELECT fulfillment.submit_captain_assignment_document($1::uuid,$2::uuid,$3::bigint,$4::bigint,$5::text,$6::text,$7::date,$8::bigint)::jsonb AS result
`

type SubmitCaptainAssignmentDocumentParams struct {
	Subject          pgtype.UUID
	RequestID        pgtype.UUID
	VehicleID        pgtype.Int8
	IdentityRevision pgtype.Int8
	DocType          string
	DocNumber        string
	ExpiresOn        pgtype.Date
	ExpectedRevision int64
}

func (q *Queries) SubmitCaptainAssignmentDocument(ctx context.Context, arg SubmitCaptainAssignmentDocumentParams) ([]byte, error) {
	row := q.db.QueryRow(ctx, submitCaptainAssignmentDocument,
		arg.Subject, arg.RequestID, arg.VehicleID, arg.IdentityRevision,
		arg.DocType, arg.DocNumber, arg.ExpiresOn, arg.ExpectedRevision,
	)
	var result []byte
	err := row.Scan(&result)
	return result, err
}

const listCaptainRegisteredVehicleHolds = `-- name: ListCaptainRegisteredVehicleHolds :one
SELECT fulfillment.list_captain_registered_vehicle_holds($1::uuid,$2::bigint,$3::bigint)::jsonb AS result
`

type ListCaptainRegisteredVehicleHoldsParams struct {
	Subject   pgtype.UUID
	VehicleID int64
	BeforeID  pgtype.Int8
}

func (q *Queries) ListCaptainRegisteredVehicleHolds(ctx context.Context, arg ListCaptainRegisteredVehicleHoldsParams) ([]byte, error) {
	row := q.db.QueryRow(ctx, listCaptainRegisteredVehicleHolds, arg.Subject, arg.VehicleID, arg.BeforeID)
	var result []byte
	err := row.Scan(&result)
	return result, err
}

const listOperatorAssignmentDocuments = `-- name: ListOperatorAssignmentDocuments :one
SELECT fulfillment.list_operator_assignment_documents($1::uuid,$2::bigint,$3::bigint,$4::bigint)::jsonb AS result
`

type ListOperatorAssignmentDocumentsParams struct {
	Subject   pgtype.UUID
	CaptainID pgtype.Int8
	VehicleID pgtype.Int8
	BeforeID  pgtype.Int8
}

func (q *Queries) ListOperatorAssignmentDocuments(ctx context.Context, arg ListOperatorAssignmentDocumentsParams) ([]byte, error) {
	row := q.db.QueryRow(ctx, listOperatorAssignmentDocuments, arg.Subject, arg.CaptainID, arg.VehicleID, arg.BeforeID)
	var result []byte
	err := row.Scan(&result)
	return result, err
}

const reviewAssignmentDocument = `-- name: ReviewAssignmentDocument :one
SELECT fulfillment.review_assignment_document($1::uuid,$2::uuid,$3::bigint,$4::bigint,$5::text,$6::text)::jsonb AS result
`

type ReviewAssignmentDocumentParams struct {
	Subject          pgtype.UUID
	RequestID        pgtype.UUID
	DocID            int64
	ExpectedRevision int64
	Decision         string
	Note             pgtype.Text
}

func (q *Queries) ReviewAssignmentDocument(ctx context.Context, arg ReviewAssignmentDocumentParams) ([]byte, error) {
	row := q.db.QueryRow(ctx, reviewAssignmentDocument,
		arg.Subject, arg.RequestID, arg.DocID, arg.ExpectedRevision, arg.Decision, arg.Note,
	)
	var result []byte
	err := row.Scan(&result)
	return result, err
}

const placeRegisteredVehicleHold = `-- name: PlaceRegisteredVehicleHold :one
SELECT fulfillment.place_registered_vehicle_hold($1::uuid,$2::uuid,$3::bigint,$4::bigint,$5::text,$6::text)::jsonb AS result
`

type PlaceRegisteredVehicleHoldParams struct {
	Subject          pgtype.UUID
	RequestID        pgtype.UUID
	VehicleID        int64
	IdentityRevision int64
	Reason           string
	ReturnConditions string
}

func (q *Queries) PlaceRegisteredVehicleHold(ctx context.Context, arg PlaceRegisteredVehicleHoldParams) ([]byte, error) {
	row := q.db.QueryRow(ctx, placeRegisteredVehicleHold,
		arg.Subject, arg.RequestID, arg.VehicleID, arg.IdentityRevision, arg.Reason, arg.ReturnConditions,
	)
	var result []byte
	err := row.Scan(&result)
	return result, err
}

const listOperatorRegisteredVehicleHolds = `-- name: ListOperatorRegisteredVehicleHolds :one
SELECT fulfillment.list_operator_registered_vehicle_holds($1::uuid,$2::bigint,$3::bigint)::jsonb AS result
`

type ListOperatorRegisteredVehicleHoldsParams struct {
	Subject   pgtype.UUID
	VehicleID int64
	BeforeID  pgtype.Int8
}

func (q *Queries) ListOperatorRegisteredVehicleHolds(ctx context.Context, arg ListOperatorRegisteredVehicleHoldsParams) ([]byte, error) {
	row := q.db.QueryRow(ctx, listOperatorRegisteredVehicleHolds, arg.Subject, arg.VehicleID, arg.BeforeID)
	var result []byte
	err := row.Scan(&result)
	return result, err
}

const releaseRegisteredVehicleHold = `-- name: ReleaseRegisteredVehicleHold :one
SELECT fulfillment.release_registered_vehicle_hold($1::uuid,$2::uuid,$3::bigint,$4::bigint,$5::text)::jsonb AS result
`

type ReleaseRegisteredVehicleHoldParams struct {
	Subject          pgtype.UUID
	RequestID        pgtype.UUID
	HoldID           int64
	ExpectedRevision int64
	Note             string
}

func (q *Queries) ReleaseRegisteredVehicleHold(ctx context.Context, arg ReleaseRegisteredVehicleHoldParams) ([]byte, error) {
	row := q.db.QueryRow(ctx, releaseRegisteredVehicleHold,
		arg.Subject, arg.RequestID, arg.HoldID, arg.ExpectedRevision, arg.Note,
	)
	var result []byte
	err := row.Scan(&result)
	return result, err
}

const reconcileLegacyVehicleHold = `-- name: ReconcileLegacyVehicleHold :one
SELECT fulfillment.reconcile_legacy_vehicle_hold($1::uuid,$2::uuid,$3::bigint,$4::bigint,$5::bigint,$6::text)::jsonb AS result
`

type ReconcileLegacyVehicleHoldParams struct {
	Subject          pgtype.UUID
	RequestID        pgtype.UUID
	HoldID           int64
	VehicleID        int64
	IdentityRevision int64
	Note             string
}

func (q *Queries) ReconcileLegacyVehicleHold(ctx context.Context, arg ReconcileLegacyVehicleHoldParams) ([]byte, error) {
	row := q.db.QueryRow(ctx, reconcileLegacyVehicleHold,
		arg.Subject, arg.RequestID, arg.HoldID, arg.VehicleID, arg.IdentityRevision, arg.Note,
	)
	var result []byte
	err := row.Scan(&result)
	return result, err
}

const getCaptainVehicleServicePolicy = `-- name: GetCaptainVehicleServicePolicy :one
SELECT fulfillment.get_captain_vehicle_service_policy($1::uuid,$2::text)::jsonb AS result
`

type GetCaptainVehicleServicePolicyParams struct {
	Subject     pgtype.UUID
	ServiceName string
}

func (q *Queries) GetCaptainVehicleServicePolicy(ctx context.Context, arg GetCaptainVehicleServicePolicyParams) ([]byte, error) {
	row := q.db.QueryRow(ctx, getCaptainVehicleServicePolicy, arg.Subject, arg.ServiceName)
	var result []byte
	err := row.Scan(&result)
	return result, err
}

const getOperatorVehicleServicePolicy = `-- name: GetOperatorVehicleServicePolicy :one
SELECT fulfillment.get_operator_vehicle_service_policy($1::uuid,$2::text)::jsonb AS result
`

type GetOperatorVehicleServicePolicyParams struct {
	Subject     pgtype.UUID
	ServiceName string
}

func (q *Queries) GetOperatorVehicleServicePolicy(ctx context.Context, arg GetOperatorVehicleServicePolicyParams) ([]byte, error) {
	row := q.db.QueryRow(ctx, getOperatorVehicleServicePolicy, arg.Subject, arg.ServiceName)
	var result []byte
	err := row.Scan(&result)
	return result, err
}

const publishVehicleServicePolicy = `-- name: PublishVehicleServicePolicy :one
SELECT fulfillment.publish_vehicle_service_policy($1::uuid,$2::uuid,$3::text,$4::bigint,$5::jsonb)::jsonb AS result
`

type PublishVehicleServicePolicyParams struct {
	Subject         pgtype.UUID
	RequestID       pgtype.UUID
	ServiceName     string
	ExpectedVersion int64
	Rules           []byte
}

func (q *Queries) PublishVehicleServicePolicy(ctx context.Context, arg PublishVehicleServicePolicyParams) ([]byte, error) {
	row := q.db.QueryRow(ctx, publishVehicleServicePolicy,
		arg.Subject, arg.RequestID, arg.ServiceName, arg.ExpectedVersion, arg.Rules,
	)
	var result []byte
	err := row.Scan(&result)
	return result, err
}

const getVehicleAssignmentActivation = `-- name: GetVehicleAssignmentActivation :one
SELECT fulfillment.get_vehicle_assignment_activation($1::uuid)::jsonb AS result
`

func (q *Queries) GetVehicleAssignmentActivation(ctx context.Context, subject pgtype.UUID) ([]byte, error) {
	row := q.db.QueryRow(ctx, getVehicleAssignmentActivation, subject)
	var result []byte
	err := row.Scan(&result)
	return result, err
}

const activateVehicleAssignment = `-- name: ActivateVehicleAssignment :one
SELECT fulfillment.activate_vehicle_assignment($1::uuid,$2::uuid,$3::bigint)::jsonb AS result
`

type ActivateVehicleAssignmentParams struct {
	Subject          pgtype.UUID
	RequestID        pgtype.UUID
	ExpectedRevision int64
}

func (q *Queries) ActivateVehicleAssignment(ctx context.Context, arg ActivateVehicleAssignmentParams) ([]byte, error) {
	row := q.db.QueryRow(ctx, activateVehicleAssignment, arg.Subject, arg.RequestID, arg.ExpectedRevision)
	var result []byte
	err := row.Scan(&result)
	return result, err
}

const deliveryActionWithVehicle = `-- name: DeliveryActionWithVehicle :one
SELECT fulfillment.transition_with_vehicle($1::uuid,$2::bigint,$3::bigint,$4::text,NULL::bigint,$5::bigint,$6::bigint,$7::bigint)::bigint AS revision
`

type DeliveryActionWithVehicleParams struct {
	Subject           pgtype.UUID
	TargetOrder       int64
	Expected          int64
	Action            string
	VehicleID         int64
	SelectionRevision int64
	IdentityRevision  int64
}

func (q *Queries) DeliveryActionWithVehicle(ctx context.Context, arg DeliveryActionWithVehicleParams) (int64, error) {
	row := q.db.QueryRow(ctx, deliveryActionWithVehicle,
		arg.Subject, arg.TargetOrder, arg.Expected, arg.Action,
		arg.VehicleID, arg.SelectionRevision, arg.IdentityRevision,
	)
	var revision int64
	err := row.Scan(&revision)
	return revision, err
}
