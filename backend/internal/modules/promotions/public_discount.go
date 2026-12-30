package promotions

import (
	"encoding/json"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/modules/promotions/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Promotions) QuotePublicStoreDiscount(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) || r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 4096, []string{"subtotalMinor", "currency"}, nil)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	subtotal, valid := httpapi.ParseStrictInt64(fields["subtotalMinor"], 0, 9007199254740991)
	currency, currencyOK := fields["currency"].(string)
	if !valid || !currencyOK || !httpapi.ValidCurrencyCodeSyntax(currency) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublicDiscountQuote(r.Context(), queries.PublicDiscountQuoteParams{StoreID: id, Subtotal: subtotal, Currency: currency})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "400" {
		httpapi.WriteError(w, 400)
		return
	}
	if string(raw) == "404" {
		httpapi.WriteError(w, 404)
		return
	}
	var quote struct {
		Discount           *httpapi.PublicDiscount `json:"discount"`
		FinalSubtotalMinor int64                   `json:"finalSubtotalMinor"`
	}
	if json.Unmarshal(raw, &quote) != nil || quote.FinalSubtotalMinor < 0 || quote.FinalSubtotalMinor > subtotal ||
		(quote.Discount == nil && quote.FinalSubtotalMinor != subtotal) ||
		(quote.Discount != nil && (!httpapi.ValidSafeID(quote.Discount.CampaignId) || quote.Discount.Code == "" ||
			quote.Discount.FundingSource != httpapi.PublicDiscountFundingSourceMerchant ||
			quote.Discount.DiscountMinor <= 0 || quote.Discount.DiscountMinor != subtotal-quote.FinalSubtotalMinor ||
			quote.Discount.FinalSubtotalMinor != quote.FinalSubtotalMinor)) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, quote)
}
