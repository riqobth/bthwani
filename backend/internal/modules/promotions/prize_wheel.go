package promotions

import (
	"crypto/rand"
	"encoding/json"
	"io"
	"math/big"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/promotions/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func wheelError(w http.ResponseWriter, err error) {
	if httpapi.PGCode(err) == "BT012" || httpapi.PGCode(err) == "BT013" {
		httpapi.WriteError(w, 409)
		return
	}
	writeLoyaltyError(w, decodeLoyaltyPGError(err))
}

func (a Promotions) readSyntheticPrizeWheel(w http.ResponseWriter, r *http.Request, operator bool) {
	w.Header().Set("Cache-Control", "no-store")
	var subject pgtype.UUID
	if operator {
		id, ok := a.requireOperator(w, r)
		if !ok {
			return
		}
		subject = pgtype.UUID{Bytes: id, Valid: true}
	} else {
		id, ok := a.requireLinkedSubject(w, r)
		if !ok {
			return
		}
		subject = pgtype.UUID{Bytes: id, Valid: true}
	}
	raw, err := a.queries.SyntheticPrizeWheelState(r.Context(), queries.SyntheticPrizeWheelStateParams{Subject: subject, OperatorView: operator})
	if err != nil {
		wheelError(w, err)
		return
	}
	writeSyntheticPrizeWheel(w, raw, operator)
}

func writeSyntheticPrizeWheel(w http.ResponseWriter, raw []byte, operator bool) {
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var state httpapi.SyntheticPrizeWheelState
	if json.Unmarshal(raw, &state) != nil || state.BudgetPoints < 1 || state.BudgetPoints > 1000000 ||
		state.BudgetRevision < 0 || (operator && state.Result != nil) || state.AwardedPoints < 0 ||
		state.RemainingPoints != state.BudgetPoints-state.AwardedPoints || len(state.Odds) != 3 {
		httpapi.WriteError(w, 503)
		return
	}
	var odds int64
	for _, tier := range state.Odds {
		if tier.Points < 0 || tier.ChancesBps <= 0 {
			httpapi.WriteError(w, 503)
			return
		}
		odds += int64(tier.ChancesBps)
	}
	if odds != 10000 {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, state)
}

func (a Promotions) SetOperatorSyntheticPrizeWheelBudget(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 4096,
		[]string{"requestId", "expectedRevision", "budgetPoints"}, nil)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	id, idOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	revision, revisionOK := httpapi.ParseStrictInt64(fields["expectedRevision"], 0, 2147483646)
	cap, capOK := httpapi.ParseStrictInt64(fields["budgetPoints"], 1, 1000000)
	if !idOK || !revisionOK || !capOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SetSyntheticPrizeWheelBudget(r.Context(), queries.SetSyntheticPrizeWheelBudgetParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestKey: pgtype.UUID{Bytes: id, Valid: true},
		Expected: int32(revision), Cap: int32(cap),
	})
	if err != nil {
		wheelError(w, err)
		return
	}
	writeSyntheticPrizeWheel(w, raw, true)
}

func (a Promotions) GetSyntheticPrizeWheel(w http.ResponseWriter, r *http.Request) {
	a.readSyntheticPrizeWheel(w, r, false)
}
func (a Promotions) GetOperatorSyntheticPrizeWheel(w http.ResponseWriter, r *http.Request) {
	a.readSyntheticPrizeWheel(w, r, true)
}
func (a Promotions) SpinDeliveryStudyWheel(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if r.Body != nil {
		body, err := io.ReadAll(io.LimitReader(r.Body, 1))
		if err != nil || len(body) != 0 {
			httpapi.WriteError(w, 400)
			return
		}
	}
	roll, err := rand.Int(rand.Reader, big.NewInt(10000))
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	raw, err := a.queries.SpinSyntheticPrizeWheel(r.Context(), queries.SpinSyntheticPrizeWheelParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Roll: int32(roll.Int64()),
	})
	if err != nil {
		wheelError(w, err)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var result httpapi.DeliveryStudyWheelSpinResult
	if json.Unmarshal(raw, &result) != nil || !result.SyntheticOnly || !result.CommercialActivationPending ||
		result.PrizeUnits < 0 || result.RemainingBudgetUnits < 0 {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}
