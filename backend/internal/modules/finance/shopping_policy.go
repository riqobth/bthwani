package finance

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Finance) GetOperatorShoppingPaymentPolicy(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	raw, err := a.queries.ReadShoppingPaymentPolicy(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	writeShoppingPolicy(w, raw, err)
}
func (a Finance) SetOperatorShoppingPaymentPolicy(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 2048, "revision", "initialBps", "requestId")
	revision, rok := httpapi.ParseStrictInt64(fields["revision"], 1, 9007199254740991)
	bps, bok := httpapi.ParseStrictInt64(fields["initialBps"], 1, 10000)
	key, kok := httpapi.ParseNonNilUUID(fields["requestId"])
	if !ok || !rok || !bok || !kok || bps < 1 || bps > 10000 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublishShoppingPaymentPolicy(r.Context(), queries.PublishShoppingPaymentPolicyParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Expected: revision, Bps: int32(bps), Key: pgtype.UUID{Bytes: key, Valid: true}})
	writeShoppingPolicy(w, raw, err)
}
func writeShoppingPolicy(w http.ResponseWriter, raw []byte, err error) {
	if err != nil {
		if code, ok := httpapi.PGErrorCode(err); ok {
			switch code {
			case "42501":
				httpapi.WriteError(w, 403)
				return
			case "22023":
				httpapi.WriteError(w, 400)
				return
			case "PT409":
				httpapi.WriteError(w, 409)
				return
			}
		}
		httpapi.WriteError(w, 503)
		return
	}
	if !json.Valid(raw) {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_, _ = w.Write(raw)
}

func (a Finance) ClearOperatorShoppingDelivery(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ClearShoppingDelivery(r.Context(), queries.ClearShoppingDeliveryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Evidence: id})
	writeShoppingPolicy(w, raw, err)
}
