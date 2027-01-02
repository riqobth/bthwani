package finance

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const maxPickupCommissionMinor int64 = 9007199254740991

func (a Finance) GetMerchantPickupCommission(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.MerchantPickupCommissionBalances(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if data == nil || string(data) == "null" {
		httpapi.WriteError(w, 403)
		return
	}
	var balances httpapi.MerchantPickupCommissionBalances
	decoder := json.NewDecoder(bytes.NewReader(data))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&balances) != nil || decoder.Decode(new(any)) != io.EOF || balances == nil || len(balances) > 17576 {
		httpapi.WriteError(w, 503)
		return
	}
	for i, b := range balances {
		if !httpapi.ValidCurrencyCodeSyntax(b.Currency) || b.OutstandingMinor < 0 || b.OutstandingMinor > maxPickupCommissionMinor ||
			b.AvailableMinor < 0 || b.AvailableMinor > maxPickupCommissionMinor || (i > 0 && balances[i-1].Currency >= b.Currency) {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, balances)
}

func (a Finance) RemitMerchantPickupCommission(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "currency", "amountMinor")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	request, rOK := fields["requestId"].(string)
	currency, cOK := fields["currency"].(string)
	id, idOK := httpapi.ParseCanonicalUUID(request)
	amount, amountOK := httpapi.ParseStrictInt64(fields["amountMinor"], 1, maxPickupCommissionMinor)
	if !rOK || !cOK || !idOK || !amountOK || !httpapi.ValidCurrencyCodeSyntax(currency) {
		httpapi.WriteError(w, 400)
		return
	}
	entry, err := a.queries.RemitMerchantPickupCommission(r.Context(), financequeries.RemitMerchantPickupCommissionParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Currency: currency, Amount: amount, RequestID: pgtype.UUID{Bytes: id, Valid: true},
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case entry == 0:
		httpapi.WriteError(w, 403)
	case entry == -1:
		httpapi.WriteError(w, 409)
	case entry == -2:
		httpapi.WriteError(w, 400)
	case entry < 1 || entry > maxPickupCommissionMinor:
		httpapi.WriteError(w, 503)
	default:
		httpapi.WriteJSON(w, 200, map[string]any{"requestId": request, "currency": currency, "amountMinor": amount, "entryId": entry})
	}
}
