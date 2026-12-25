package fulfillment

import (
	"encoding/json"
	"net/http"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func assignmentRawInput[T any](r *http.Request, maxBytes int) (T, bool) {
	var body T
	if r.Body == nil {
		return body, false
	}
	dec := json.NewDecoder(http.MaxBytesReader(nil, r.Body, int64(maxBytes)))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&body); err != nil {
		return body, false
	}
	if err := dec.Decode(new(any)); err == nil {
		return body, false
	}
	return body, true
}

func validAssignmentUUID(id uuid.UUID) bool {
	return id != uuid.Nil
}

func writeAssignmentRaw(w http.ResponseWriter, raw []byte, err error) {
	if !registryResult(w, raw, err) {
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func optionalSafeID(id *int64) (pgtype.Int8, bool) {
	if id == nil {
		return pgtype.Int8{}, true
	}
	if !httpapi.ValidSafeID(*id) {
		return pgtype.Int8{}, false
	}
	return pgtype.Int8{Int64: *id, Valid: true}, true
}

func (a Fulfillment) GetCaptainVehicleAssignmentContext(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.GetCaptainVehicleAssignmentContext(r.Context(), registrySubject(subject))
	writeAssignmentRaw(w, raw, err)
}

func (a Fulfillment) ListCaptainAssignmentDocuments(w http.ResponseWriter, r *http.Request, params httpapi.ListCaptainAssignmentDocumentsParams) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	vehicleID, ok := optionalSafeID(params.VehicleId)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	before, ok := registryCursor(w, params.Before)
	if !ok {
		return
	}
	raw, err := a.queries.ListCaptainAssignmentDocuments(r.Context(), queries.ListCaptainAssignmentDocumentsParams{
		Subject:   registrySubject(subject),
		VehicleID: vehicleID,
		BeforeID:  before,
	})
	writeAssignmentRaw(w, raw, err)
}

func (a Fulfillment) SubmitCaptainAssignmentDocument(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	body, ok := assignmentRawInput[httpapi.SubmitAssignmentDocumentInput](r, 8192)
	if !ok || !validAssignmentUUID(uuid.UUID(body.RequestId)) || !body.Type.Valid() ||
		body.Revision < 0 || body.Revision > 9007199254740991 ||
		strings.TrimSpace(body.Number) == "" || !httpapi.ValidTextField(strings.TrimSpace(body.Number), 64) {
		httpapi.WriteError(w, 400)
		return
	}
	vehicleID, ok := optionalSafeID(body.VehicleId)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	identityRev, ok := optionalSafeID(body.IdentityRevision)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	if vehicleID.Valid != identityRev.Valid {
		httpapi.WriteError(w, 400)
		return
	}
	var expiresOn pgtype.Date
	if body.ExpiresOn != nil {
		parsed, err := time.Parse("2006-01-02", *body.ExpiresOn)
		if err != nil {
			httpapi.WriteError(w, 400)
			return
		}
		expiresOn = pgtype.Date{Time: parsed, Valid: true}
	}
	raw, err := a.queries.SubmitCaptainAssignmentDocument(r.Context(), queries.SubmitCaptainAssignmentDocumentParams{
		Subject:          registrySubject(subject),
		RequestID:        registrySubject(uuid.UUID(body.RequestId)),
		VehicleID:        vehicleID,
		IdentityRevision: identityRev,
		DocType:          string(body.Type),
		DocNumber:        strings.TrimSpace(body.Number),
		ExpiresOn:        expiresOn,
		ExpectedRevision: body.Revision,
	})
	writeAssignmentRaw(w, raw, err)
}

func (a Fulfillment) ListCaptainRegisteredVehicleHolds(w http.ResponseWriter, r *http.Request, vehicleId int64, params httpapi.ListCaptainRegisteredVehicleHoldsParams) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(vehicleId) {
		httpapi.WriteError(w, 400)
		return
	}
	before, ok := registryCursor(w, params.Before)
	if !ok {
		return
	}
	raw, err := a.queries.ListCaptainRegisteredVehicleHolds(r.Context(), queries.ListCaptainRegisteredVehicleHoldsParams{
		Subject:   registrySubject(subject),
		VehicleID: vehicleId,
		BeforeID:  before,
	})
	writeAssignmentRaw(w, raw, err)
}

func (a Fulfillment) ListOperatorAssignmentDocuments(w http.ResponseWriter, r *http.Request, params httpapi.ListOperatorAssignmentDocumentsParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	captainID, ok := optionalSafeID(params.CaptainPersonId)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	vehicleID, ok := optionalSafeID(params.VehicleId)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	before, ok := registryCursor(w, params.Before)
	if !ok {
		return
	}
	raw, err := a.queries.ListOperatorAssignmentDocuments(r.Context(), queries.ListOperatorAssignmentDocumentsParams{
		Subject:   registrySubject(subject),
		CaptainID: captainID,
		VehicleID: vehicleID,
		BeforeID:  before,
	})
	writeAssignmentRaw(w, raw, err)
}

func (a Fulfillment) ReviewAssignmentDocument(w http.ResponseWriter, r *http.Request, documentId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(documentId) {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := assignmentRawInput[httpapi.ReviewAssignmentDocumentInput](r, 8192)
	if !ok || !validAssignmentUUID(uuid.UUID(body.RequestId)) || !httpapi.ValidSafeID(body.Revision) || !body.Decision.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	noteTrim := strings.TrimSpace(body.Note)
	if noteTrim != "" && !httpapi.ValidTextField(noteTrim, 240) {
		httpapi.WriteError(w, 400)
		return
	}
	if string(body.Decision) == "rejected" && noteTrim == "" {
		httpapi.WriteError(w, 400)
		return
	}
	var note pgtype.Text
	if noteTrim != "" {
		note = pgtype.Text{String: noteTrim, Valid: true}
	}
	raw, err := a.queries.ReviewAssignmentDocument(r.Context(), queries.ReviewAssignmentDocumentParams{
		Subject:          registrySubject(subject),
		RequestID:        registrySubject(uuid.UUID(body.RequestId)),
		DocID:            documentId,
		ExpectedRevision: body.Revision,
		Decision:         string(body.Decision),
		Note:             note,
	})
	writeAssignmentRaw(w, raw, err)
}

func (a Fulfillment) PlaceRegisteredVehicleHold(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	body, ok := assignmentRawInput[httpapi.PlaceRegisteredVehicleHoldInput](r, 8192)
	reason := strings.TrimSpace(body.Reason)
	cond := strings.TrimSpace(body.ReturnConditions)
	if !ok || !validAssignmentUUID(uuid.UUID(body.RequestId)) ||
		!httpapi.ValidSafeID(body.VehicleId) || !httpapi.ValidSafeID(body.IdentityRevision) ||
		reason == "" || !httpapi.ValidTextField(reason, 500) ||
		cond == "" || !httpapi.ValidTextField(cond, 500) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PlaceRegisteredVehicleHold(r.Context(), queries.PlaceRegisteredVehicleHoldParams{
		Subject:          registrySubject(subject),
		RequestID:        registrySubject(uuid.UUID(body.RequestId)),
		VehicleID:        body.VehicleId,
		IdentityRevision: body.IdentityRevision,
		Reason:           reason,
		ReturnConditions: cond,
	})
	writeAssignmentRaw(w, raw, err)
}

func (a Fulfillment) ListOperatorRegisteredVehicleHolds(w http.ResponseWriter, r *http.Request, vehicleId int64, params httpapi.ListOperatorRegisteredVehicleHoldsParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(vehicleId) {
		httpapi.WriteError(w, 400)
		return
	}
	before, ok := registryCursor(w, params.Before)
	if !ok {
		return
	}
	raw, err := a.queries.ListOperatorRegisteredVehicleHolds(r.Context(), queries.ListOperatorRegisteredVehicleHoldsParams{
		Subject:   registrySubject(subject),
		VehicleID: vehicleId,
		BeforeID:  before,
	})
	writeAssignmentRaw(w, raw, err)
}

func (a Fulfillment) ReleaseRegisteredVehicleHold(w http.ResponseWriter, r *http.Request, holdId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(holdId) {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := assignmentRawInput[httpapi.ReleaseRegisteredVehicleHoldInput](r, 8192)
	note := strings.TrimSpace(body.Note)
	if !ok || !validAssignmentUUID(uuid.UUID(body.RequestId)) || !httpapi.ValidSafeID(body.Revision) ||
		note == "" || !httpapi.ValidTextField(note, 500) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReleaseRegisteredVehicleHold(r.Context(), queries.ReleaseRegisteredVehicleHoldParams{
		Subject:          registrySubject(subject),
		RequestID:        registrySubject(uuid.UUID(body.RequestId)),
		HoldID:           holdId,
		ExpectedRevision: body.Revision,
		Note:             note,
	})
	writeAssignmentRaw(w, raw, err)
}

func (a Fulfillment) ReconcileLegacyVehicleHold(w http.ResponseWriter, r *http.Request, holdId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(holdId) {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := assignmentRawInput[httpapi.ReconcileLegacyVehicleHoldInput](r, 8192)
	note := strings.TrimSpace(body.Note)
	if !ok || !validAssignmentUUID(uuid.UUID(body.RequestId)) ||
		!httpapi.ValidSafeID(body.VehicleId) || !httpapi.ValidSafeID(body.IdentityRevision) ||
		note == "" || !httpapi.ValidTextField(note, 500) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReconcileLegacyVehicleHold(r.Context(), queries.ReconcileLegacyVehicleHoldParams{
		Subject:          registrySubject(subject),
		RequestID:        registrySubject(uuid.UUID(body.RequestId)),
		HoldID:           holdId,
		VehicleID:        body.VehicleId,
		IdentityRevision: body.IdentityRevision,
		Note:             note,
	})
	writeAssignmentRaw(w, raw, err)
}

func (a Fulfillment) GetCaptainVehicleServicePolicy(w http.ResponseWriter, r *http.Request, service httpapi.VehicleServicePolicyService) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if !service.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetCaptainVehicleServicePolicy(r.Context(), queries.GetCaptainVehicleServicePolicyParams{
		Subject:     registrySubject(subject),
		ServiceName: string(service),
	})
	writeAssignmentRaw(w, raw, err)
}

func (a Fulfillment) GetOperatorVehicleServicePolicy(w http.ResponseWriter, r *http.Request, service httpapi.VehicleServicePolicyService) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !service.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetOperatorVehicleServicePolicy(r.Context(), queries.GetOperatorVehicleServicePolicyParams{
		Subject:     registrySubject(subject),
		ServiceName: string(service),
	})
	writeAssignmentRaw(w, raw, err)
}

func (a Fulfillment) PublishVehicleServicePolicy(w http.ResponseWriter, r *http.Request, service httpapi.VehicleServicePolicyService) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !service.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := assignmentRawInput[httpapi.PublishVehicleServicePolicyInput](r, 16384)
	if !ok || !validAssignmentUUID(uuid.UUID(body.RequestId)) ||
		body.Version < 0 || body.Version > 9007199254740991 {
		httpapi.WriteError(w, 400)
		return
	}
	rules, err := json.Marshal(body.Policy)
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublishVehicleServicePolicy(r.Context(), queries.PublishVehicleServicePolicyParams{
		Subject:         registrySubject(subject),
		RequestID:       registrySubject(uuid.UUID(body.RequestId)),
		ServiceName:     string(service),
		ExpectedVersion: body.Version,
		Rules:           rules,
	})
	writeAssignmentRaw(w, raw, err)
}

func (a Fulfillment) GetVehicleAssignmentActivation(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.GetVehicleAssignmentActivation(r.Context(), registrySubject(subject))
	writeAssignmentRaw(w, raw, err)
}

func (a Fulfillment) ActivateVehicleAssignment(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	body, ok := assignmentRawInput[httpapi.ActivateVehicleAssignmentInput](r, 4096)
	if !ok || !validAssignmentUUID(uuid.UUID(body.RequestId)) || !httpapi.ValidSafeID(body.Revision) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ActivateVehicleAssignment(r.Context(), queries.ActivateVehicleAssignmentParams{
		Subject:          registrySubject(subject),
		RequestID:        registrySubject(uuid.UUID(body.RequestId)),
		ExpectedRevision: body.Revision,
	})
	writeAssignmentRaw(w, raw, err)
}
