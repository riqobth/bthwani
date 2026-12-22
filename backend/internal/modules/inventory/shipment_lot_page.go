package inventory

import (
	"encoding/json"
	"net/http"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type shipmentLot struct {
	LotID     uuid.UUID `json:"lotId"`
	Code      string    `json:"code"`
	Unit      string    `json:"unit"`
	ExpiresOn *string   `json:"expiresOn"`
	Quantity  int32     `json:"quantity"`
}
type shipmentLotPage struct {
	ShipmentID uuid.UUID     `json:"shipmentId"`
	Lots       []shipmentLot `json:"lots"`
	Untracked  int32         `json:"untracked"`
	Next       *uuid.UUID    `json:"next"`
}

func (a Inventory) GetStoreItemStockShipmentLotPage(w http.ResponseWriter, r *http.Request, store, item int64, shipment uuid.UUID, params httpapi.GetStoreItemStockShipmentLotPageParams) {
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
	raw, err := a.queries.OwnerShipmentLotPage(r.Context(), queries.OwnerShipmentLotPageParams{
		Subject: bundleUUID(subject), TargetStore: store, TargetOffer: item, Shipment: bundleUUID(shipment), AfterID: after})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out shipmentLotPage
	if json.Unmarshal(raw, &out) != nil || out.ShipmentID != shipment || out.Lots == nil || len(out.Lots) > 100 || out.Untracked < 0 {
		httpapi.WriteError(w, 503)
		return
	}
	previous := uuid.Nil.String()
	if params.After != nil {
		previous = params.After.String()
	}
	for _, lot := range out.Lots {
		if lot.LotID == uuid.Nil || lot.LotID.String() <= previous || lot.Code == "" || lot.Unit == "" || lot.Quantity <= 0 {
			httpapi.WriteError(w, 503)
			return
		}
		if lot.ExpiresOn != nil {
			if _, err := time.Parse("2006-01-02", *lot.ExpiresOn); err != nil {
				httpapi.WriteError(w, 503)
				return
			}
		}
		previous = lot.LotID.String()
	}
	if out.Next != nil && (len(out.Lots) != 100 || out.Next.String() != previous) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
