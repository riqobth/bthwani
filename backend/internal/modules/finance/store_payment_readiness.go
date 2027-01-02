package finance

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"net/url"

	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validCheckoutCurrencyQuery(query url.Values, currency string) bool {
	return httpapi.ValidCurrencyCodeSyntax(currency) && len(query) == 1 &&
		len(query["currency"]) == 1 && query.Get("currency") == currency
}

func validCheckoutReadiness(state string) bool {
	return state == "wallet" || state == "cash" || state == "pickup_cash" || state == "pickup_choice" || state == "mixed" || state == "choice" || state == "agreement_gap"
}

// GetStoreCheckoutPaymentReadiness exposes only the public checkout decision.
// Order creation independently captures the current terms at commitment.
func (a Finance) GetStoreCheckoutPaymentReadiness(w http.ResponseWriter, r *http.Request, id int64, params httpapi.GetStoreCheckoutPaymentReadinessParams) {
	w.Header().Set("Cache-Control", "no-store")
	if !httpapi.ValidSafeID(id) || !validCheckoutCurrencyQuery(r.URL.Query(), params.Currency) {
		httpapi.WriteError(w, 400)
		return
	}
	state, err := a.queries.CustomerCheckoutPaymentReadiness(r.Context(), financequeries.CustomerCheckoutPaymentReadinessParams{
		TargetStore: id, Curr: params.Currency,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case state == "unavailable":
		httpapi.WriteError(w, 404)
	case !validCheckoutReadiness(state):
		httpapi.WriteError(w, 503)
	default:
		httpapi.WriteJSON(w, 200, httpapi.StoreCheckoutPaymentReadiness{
			StoreId: id, Currency: params.Currency, State: httpapi.StoreCheckoutPaymentReadinessState(state),
		})
	}
}

func parseMerchantStoreReadiness(data []byte, storeID int64) (httpapi.MerchantStoreAgreementReadiness, bool) {
	var result httpapi.MerchantStoreAgreementReadiness
	decoder := json.NewDecoder(bytes.NewReader(data))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&result) != nil || decoder.Decode(new(any)) != io.EOF ||
		result.StoreId != storeID || result.GapCurrencies == nil || len(result.GapCurrencies) > 17576 {
		return result, false
	}
	for i, currency := range result.GapCurrencies {
		if !httpapi.ValidCurrencyCodeSyntax(currency) || (i > 0 && result.GapCurrencies[i-1] >= currency) {
			return result, false
		}
	}
	return result, true
}

// GetMerchantStoreAgreementReadiness requires a current owner grant in Finance.
func (a Finance) GetMerchantStoreAgreementReadiness(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.MerchantStorePaymentReadiness(r.Context(), financequeries.MerchantStorePaymentReadinessParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if data == nil {
		httpapi.WriteError(w, 404)
		return
	}
	result, valid := parseMerchantStoreReadiness(data, id)
	if !valid {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}
