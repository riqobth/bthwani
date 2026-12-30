package promotions

import (
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/promotions/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type loyaltyReview struct {
	OrderID              int64    `json:"orderId"`
	StoreID              int64    `json:"storeId"`
	Currency             string   `json:"currency"`
	GoodsSubtotalMinor   int64    `json:"goodsSubtotalMinor"`
	DiscountMinor        int64    `json:"discountMinor"`
	CandidateRevisionIDs []int64  `json:"candidateRevisionIds"`
	Reasons              []string `json:"reasons"`
	ShortfallPoints      int64    `json:"shortfallPoints"`
	ReviewCount          int64    `json:"reviewCount"`
}

type loyaltyReviewPage struct {
	Items             []loyaltyReview `json:"items"`
	NextBeforeOrderID *int64          `json:"nextBeforeOrderId"`
}

func (a Promotions) ReadLoyaltyReviewPage(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	var cursor pgtype.Int8
	if values, found := r.URL.Query()["beforeOrderId"]; found {
		if len(values) != 1 {
			httpapi.WriteError(w, 400)
			return
		}
		n, err := strconv.ParseInt(values[0], 10, 64)
		if err != nil || !httpapi.ValidSafeID(n) || strconv.FormatInt(n, 10) != values[0] {
			httpapi.WriteError(w, 400)
			return
		}
		cursor = pgtype.Int8{Int64: n, Valid: true}
	}
	raw, err := a.queries.ReadLoyaltyReviewPage(r.Context(), queries.ReadLoyaltyReviewPageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeOrder: cursor,
	})
	if err != nil {
		writeLoyaltyError(w, err)
		return
	}
	var page loyaltyReviewPage
	if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 100 ||
		(page.NextBeforeOrderID != nil && (!httpapi.ValidSafeID(*page.NextBeforeOrderID) || len(page.Items) != 100)) {
		httpapi.WriteError(w, 503)
		return
	}
	var previous int64
	for _, item := range page.Items {
		valid := httpapi.ValidSafeID(item.OrderID) && httpapi.ValidSafeID(item.StoreID) &&
			httpapi.ValidCurrencyCodeSyntax(item.Currency) && item.GoodsSubtotalMinor >= 0 &&
			item.GoodsSubtotalMinor <= 9007199254740991 && item.DiscountMinor >= 0 &&
			item.DiscountMinor <= item.GoodsSubtotalMinor && item.ShortfallPoints >= 0 &&
			item.ShortfallPoints <= 9007199254740991 && httpapi.ValidSafeID(item.ReviewCount) &&
			item.CandidateRevisionIDs != nil && len(item.CandidateRevisionIDs) <= 2 && len(item.Reasons) > 0
		for _, id := range item.CandidateRevisionIDs {
			valid = valid && httpapi.ValidSafeID(id)
		}
		for _, reason := range item.Reasons {
			switch reason {
			case "overlap_review", "currency_review", "range_review", "shortfall_review", "evidence_review":
			default:
				valid = false
			}
		}
		if !valid || (previous != 0 && item.OrderID >= previous) || (cursor.Valid && item.OrderID >= cursor.Int64) {
			httpapi.WriteError(w, 503)
			return
		}
		previous = item.OrderID
	}
	if page.NextBeforeOrderID != nil && *page.NextBeforeOrderID != previous {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, page)
}
