package finance

import (
	"encoding/json"
	"net/http"

	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validCaptainTipTarget(kind string, id int64) bool {
	return (kind == "delivery" || kind == "ride") && httpapi.ValidSafeID(id)
}

func writeCaptainTip(w http.ResponseWriter, raw []byte, err error, expectedAmount int64) {
	if err != nil {
		writeWalletOwnershipError(w, err)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
	case "404":
		httpapi.WriteError(w, 404)
	case "409":
		httpapi.WriteError(w, 409)
	default:
		var result httpapi.CaptainTipContext
		if json.Unmarshal(raw, &result) != nil || !httpapi.ValidCurrencyCodeSyntax(result.Currency) ||
			(result.Tip != nil && (!httpapi.ValidSafeID(result.Tip.Id) || result.Tip.AmountMinor < 1 ||
				result.Tip.Currency != result.Currency || result.Tip.CreatedAt.IsZero())) ||
			(expectedAmount > 0 && (result.Tip == nil || result.Tip.AmountMinor != expectedAmount)) {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, result)
	}
}

func (a Finance) GetCustomerCaptainTip(w http.ResponseWriter, r *http.Request, kind string, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !validCaptainTipTarget(kind, id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CustomerCaptainTip(r.Context(), financequeries.CustomerCaptainTipParams{
		Subject: payoutUUID(subject), Kind: kind, Target: id,
	})
	writeCaptainTip(w, raw, err, 0)
}

func (a Finance) GiveCustomerCaptainTip(w http.ResponseWriter, r *http.Request, kind string, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !validCaptainTipTarget(kind, id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 1024, "requestId", "amountMinor", "currency")
	request, requestOK := fields["requestId"].(string)
	key, keyOK := httpapi.ParseNonNilUUID(request)
	amount, amountOK := httpapi.ParseStrictInt64(fields["amountMinor"], 1, 9007199254740991)
	currency, currencyOK := fields["currency"].(string)
	if !ok || !requestOK || !keyOK || !amountOK || !currencyOK || !httpapi.ValidCurrencyCodeSyntax(currency) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GiveCustomerCaptainTip(r.Context(), financequeries.GiveCustomerCaptainTipParams{
		Subject: payoutUUID(subject), Kind: kind, Target: id, RequestID: payoutUUID(key), Amount: amount, Currency: currency,
	})
	writeCaptainTip(w, raw, err, amount)
}
