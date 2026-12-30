package finance

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func writeSyntheticDeliveryFunding(w http.ResponseWriter, raw []byte, err error) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		switch httpapi.PGCode(err) {
		case "BT013", "40001":
			httpapi.WriteError(w, 409)
		case "22023", "22P02", "22003":
			httpapi.WriteError(w, 400)
		case "42501":
			httpapi.WriteError(w, 403)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if string(raw) == "null" || len(raw) == 0 {
		httpapi.WriteError(w, 404)
		return
	}
	if !deliveryFundingResponse(w, raw, nil) {
		return
	}
	var fields map[string]json.RawMessage
	var state httpapi.SyntheticDeliveryFundingState
	if json.Unmarshal(raw, &fields) != nil || len(fields) != 4 || fields["currency"] == nil ||
		fields["revision"] == nil || fields["capMinor"] == nil || fields["reservedMinor"] == nil ||
		json.Unmarshal(raw, &state) != nil || state.Currency != "YER" || state.Revision < 1 ||
		state.CapMinor < 1 || state.CapMinor > 9007199254740991 || state.ReservedMinor < 0 || state.ReservedMinor > state.CapMinor {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, state)
}

func (a Finance) GetOperatorSyntheticDeliveryFunding(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorSyntheticDeliveryFunding(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	writeSyntheticDeliveryFunding(w, raw, err)
}

func (a Finance) SetOperatorSyntheticDeliveryFunding(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if r.Body == nil || len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 4096, []string{"requestId", "expectedRevision", "capMinor"}, nil)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	id, idOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	revision, revisionOK := httpapi.ParseStrictInt32(fields["expectedRevision"], 1, 2147483646)
	capMinor, capOK := httpapi.ParseStrictInt64(fields["capMinor"], 1, 9007199254740991)
	if !idOK || !revisionOK || !capOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SetOperatorSyntheticDeliveryFunding(r.Context(), queries.SetOperatorSyntheticDeliveryFundingParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestKey: pgtype.UUID{Bytes: id, Valid: true}, Expected: revision, Cap: capMinor,
	})
	writeSyntheticDeliveryFunding(w, raw, err)
}
