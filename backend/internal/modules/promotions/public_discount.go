package promotions

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/promotions/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Promotions) QuotePublicStoreDiscount(w http.ResponseWriter, r *http.Request, id int64) {
	a.quoteStoreDiscount(w, r, id, pgtype.UUID{})
}

func (a Promotions) QuoteCustomerStoreDiscount(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	a.quoteStoreDiscount(w, r, id, pgtype.UUID{Bytes: subject, Valid: true})
}

func (a Promotions) quoteStoreDiscount(w http.ResponseWriter, r *http.Request, id int64, subject pgtype.UUID) {
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) || r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 16384, []string{"subtotalMinor", "currency"}, []string{"items", "handoverMethod"})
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
	var handover string
	if v, present := fields["handoverMethod"]; present {
		handover, valid = v.(string)
		if !valid || (handover != "pickup" && handover != "delivery") || fields["items"] == nil {
			httpapi.WriteError(w, 400)
			return
		}
	}
	var raw []byte
	var err error
	if items, ok := fields["items"]; ok {
		rows, valid := items.([]any)
		if !valid || len(rows) < 1 || len(rows) > 50 {
			httpapi.WriteError(w, 400)
			return
		}
		seen := make(map[int64]bool, len(rows))
		for _, row := range rows {
			item, valid := row.(map[string]any)
			if !valid || len(item) != 2 {
				httpapi.WriteError(w, 400)
				return
			}
			itemID, idOK := httpapi.ParseStrictInt64(item["itemId"], 1, 9007199254740991)
			_, quantityOK := httpapi.ParseStrictInt64(item["quantity"], 1, 10000)
			if !idOK || !quantityOK || seen[itemID] {
				httpapi.WriteError(w, 400)
				return
			}
			seen[itemID] = true
		}
		encoded, marshalErr := json.Marshal(items)
		if marshalErr != nil {
			httpapi.WriteError(w, 400)
			return
		}
		if handover != "" {
			raw, err = a.queries.QuantityCheckoutQuote(r.Context(), queries.QuantityCheckoutQuoteParams{
				Subject: subject, StoreID: id, Subtotal: subtotal, Currency: currency, Items: encoded, AllowPlatform: handover == "pickup",
			})
		} else {
			raw, err = a.queries.QuantityPublicQuote(r.Context(), queries.QuantityPublicQuoteParams{
				Subject: subject, StoreID: id, Subtotal: subtotal, Currency: currency, Items: encoded,
			})
		}
	} else if subject.Valid {
		raw, err = a.queries.CustomerDiscountQuote(r.Context(), queries.CustomerDiscountQuoteParams{Subject: subject, StoreID: id, Subtotal: subtotal, Currency: currency})
	} else {
		raw, err = a.queries.PublicDiscountQuote(r.Context(), queries.PublicDiscountQuoteParams{StoreID: id, Subtotal: subtotal, Currency: currency})
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == "401" {
		httpapi.WriteError(w, 401)
		return
	}
	if string(raw) == "400" {
		httpapi.WriteError(w, 400)
		return
	}
	if string(raw) == "409" {
		httpapi.WriteError(w, 409)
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
			(quote.Discount.FundingSource != httpapi.PublicDiscountFundingSourceMerchant && quote.Discount.FundingSource != httpapi.PublicDiscountFundingSourcePlatform) ||
			quote.Discount.DiscountMinor <= 0 || quote.Discount.DiscountMinor != subtotal-quote.FinalSubtotalMinor ||
			quote.Discount.FinalSubtotalMinor != quote.FinalSubtotalMinor)) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}
