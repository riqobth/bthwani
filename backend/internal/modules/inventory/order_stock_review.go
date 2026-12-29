package inventory

import (
	"bytes"
	"encoding/json"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type reviewedStockLot struct {
	LotID     uuid.UUID `json:"lotId"`
	Code      string    `json:"code"`
	Unit      string    `json:"unit"`
	ExpiresOn *string   `json:"expiresOn"`
	Stopped   bool      `json:"stopped"`
	Quantity  int64     `json:"quantity"`
}
type orderStockReview struct {
	OrderID int64              `json:"orderId"`
	Lots    []reviewedStockLot `json:"lots"`
	Next    *uuid.UUID         `json:"next"`
}

func validOrderStockReview(review orderStockReview, order int64, after *uuid.UUID) bool {
	return review.OrderID == order && validReviewedLots(review.Lots, review.Next, after)
}

func validReviewedLots(lots []reviewedStockLot, next *uuid.UUID, after *uuid.UUID) bool {
	if lots == nil || len(lots) > 100 {
		return false
	}
	var previous uuid.UUID
	if after != nil {
		previous = *after
	}
	for _, lot := range lots {
		validDate := lot.Stopped && lot.ExpiresOn == nil
		if lot.ExpiresOn != nil {
			_, validDate = lotDate(*lot.ExpiresOn)
		}
		if lot.LotID == uuid.Nil || bytes.Compare(lot.LotID[:], previous[:]) <= 0 ||
			!httpapi.ValidTextField(lot.Code, 80) || !httpapi.ValidTextField(lot.Unit, 40) ||
			lot.Code == "" || lot.Unit == "" || !validDate || lot.Quantity < 1 || lot.Quantity > 9007199254740991 {
			return false
		}
		previous = lot.LotID
	}
	return next == nil || (len(lots) == 100 && *next == previous)
}

func (a Inventory) GetStoreOrderStockReview(w http.ResponseWriter, r *http.Request, store, order int64, params httpapi.GetStoreOrderStockReviewParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(order) || (params.After != nil && *params.After == uuid.Nil) {
		httpapi.WriteError(w, 400)
		return
	}
	var after pgtype.UUID
	if params.After != nil {
		after = pgtype.UUID{Bytes: *params.After, Valid: true}
	}
	raw, err := a.queries.OwnerOrderStockReview(r.Context(), queries.OwnerOrderStockReviewParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOrder: order, AfterID: after,
	})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var review orderStockReview
	if json.Unmarshal(raw, &review) != nil || !validOrderStockReview(review, order, params.After) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, review)
}
