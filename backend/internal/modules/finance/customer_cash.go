package finance

import (
	"net/http"

	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Finance) GetStoreCheckoutCashAvailability(w http.ResponseWriter, r *http.Request, id int64, params httpapi.GetStoreCheckoutCashAvailabilityParams) {
	q := r.URL.Query()
	if !httpapi.ValidSafeID(id) || !httpapi.ValidCurrencyCodeSyntax(params.Currency) ||
		len(q) != 1 || len(q["currency"]) != 1 || q.Get("currency") != params.Currency {
		httpapi.WriteError(w, 400)
		return
	}
	availability, err := a.queries.CustomerCheckoutCashAvailable(r.Context(), financequeries.CustomerCheckoutCashAvailableParams{
		TargetStore: id, Curr: params.Currency,
	})
	if err != nil || availability < -1 || availability > 1 {
		httpapi.WriteError(w, 503)
		return
	}
	if availability == -1 {
		httpapi.WriteError(w, 404)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, httpapi.CheckoutCashAvailability{StoreId: id, Currency: params.Currency, CashAvailable: availability == 1})
}
