package inventory

import (
	"encoding/json"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type shipmentExpiryReview struct {
	ShipmentID uuid.UUID          `json:"shipmentId"`
	Lots       []reviewedStockLot `json:"lots"`
	Next       *uuid.UUID         `json:"next"`
}

func (a Inventory) GetStoreItemStockShipmentExpiryReview(w http.ResponseWriter, r *http.Request, store, item int64, shipment uuid.UUID, params httpapi.GetStoreItemStockShipmentExpiryReviewParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || shipment == uuid.Nil || (params.After != nil && *params.After == uuid.Nil) {
		httpapi.WriteError(w, 400)
		return
	}
	var after pgtype.UUID
	if params.After != nil {
		after = bundleUUID(*params.After)
	}
	raw, err := a.queries.OwnerShipmentExpiryReview(r.Context(), queries.OwnerShipmentExpiryReviewParams{
		Subject: bundleUUID(subject), TargetStore: store, TargetOffer: item, Shipment: bundleUUID(shipment), AfterID: after})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out shipmentExpiryReview
	if json.Unmarshal(raw, &out) != nil || out.ShipmentID != shipment || !validReviewedLots(out.Lots, out.Next, params.After) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
