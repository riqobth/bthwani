package promotions

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/promotions/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func writeLoyaltyProgram(w http.ResponseWriter, raw []byte, err error) {
	if err != nil {
		writeLoyaltyError(w, decodeLoyaltyPGError(err))
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var result httpapi.LoyaltyProgram
	if json.Unmarshal(raw, &result) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}

func (a Promotions) readLoyaltyProgram(w http.ResponseWriter, r *http.Request, scope string, store *int64) {
	var ok bool
	var subject pgtype.UUID
	if scope == "platform" {
		id, valid := a.requireOperator(w, r)
		ok = valid
		subject = pgtype.UUID{Bytes: id, Valid: valid}
	} else {
		id, valid := a.requireLinkedSubject(w, r)
		ok = valid
		subject = pgtype.UUID{Bytes: id, Valid: valid}
	}
	if !ok {
		return
	}
	if store != nil && !httpapi.ValidSafeID(*store) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadLoyaltyProgram(r.Context(), queries.ReadLoyaltyProgramParams{
		Subject: subject, ProgramScope: scope, StoreID: loyaltyOptInt8(store),
	})
	writeLoyaltyProgram(w, raw, err)
}

func (a Promotions) writeLoyaltyProgram(w http.ResponseWriter, r *http.Request, scope string, store *int64) {
	var ok bool
	var subject pgtype.UUID
	if scope == "platform" {
		id, valid := a.requireOperator(w, r)
		ok = valid
		subject = pgtype.UUID{Bytes: id, Valid: valid}
	} else {
		id, valid := a.requireLinkedSubject(w, r)
		ok = valid
		subject = pgtype.UUID{Bytes: id, Valid: valid}
	}
	if !ok {
		return
	}
	if store != nil && !httpapi.ValidSafeID(*store) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.LoyaltyProgramUpdate
	if r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 16<<10,
		[]string{"requestId", "fundingParty", "expectedRevision", "active", "currency", "pointsPerUnit", "eligibleMinorPerUnit", "eligibleStoreIds"}, nil)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	encoded, err := json.Marshal(fields)
	if err != nil || json.Unmarshal(encoded, &body) != nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.WriteLoyaltyProgram(r.Context(), queries.WriteLoyaltyProgramParams{
		Subject: subject, RequestID: pgtype.UUID{Bytes: body.RequestId, Valid: true}, ProgramScope: scope, StoreID: loyaltyOptInt8(store),
		FundingParty: string(body.FundingParty), ExpectedRevision: body.ExpectedRevision, Active: body.Active, Currency: body.Currency,
		PointsPerUnit: body.PointsPerUnit, EligibleMinorPerUnit: body.EligibleMinorPerUnit,
		EligibleStoreIds: body.EligibleStoreIds,
	})
	writeLoyaltyProgram(w, raw, err)
}

func (a Promotions) ReadPlatformLoyaltyProgram(w http.ResponseWriter, r *http.Request) {
	a.readLoyaltyProgram(w, r, "platform", nil)
}
func (a Promotions) WritePlatformLoyaltyProgram(w http.ResponseWriter, r *http.Request) {
	a.writeLoyaltyProgram(w, r, "platform", nil)
}
func (a Promotions) ReadStoreLoyaltyProgram(w http.ResponseWriter, r *http.Request, id int64) {
	a.readLoyaltyProgram(w, r, "store", &id)
}
func (a Promotions) WriteStoreLoyaltyProgram(w http.ResponseWriter, r *http.Request, id int64) {
	a.writeLoyaltyProgram(w, r, "store", &id)
}
