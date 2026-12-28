package inventory

import (
	"encoding/json"
	"math"
	"net/http"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validShipment(s httpapi.StockShipment, store, item int64) bool {
	return s.StoreId == store && s.ItemId == item && s.Quantity > 0 && s.Received >= 0 && s.Returned >= 0 && s.Lost >= 0 &&
		int64(s.Received)+int64(s.Returned)+int64(s.Lost) <= int64(s.Quantity) && s.Unit != "" && s.Reference != "" &&
		s.Id.String() != "00000000-0000-0000-0000-000000000000" && s.StockId.String() != "00000000-0000-0000-0000-000000000000" && s.BranchId.String() != "00000000-0000-0000-0000-000000000000"
}

func (a Inventory) ListStoreItemStockShipments(w http.ResponseWriter, r *http.Request, store, item int64, params httpapi.ListStoreItemStockShipmentsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) {
		httpapi.WriteError(w, 400)
		return
	}
	var before pgtype.UUID
	if params.Before != nil {
		if params.Before.String() == "00000000-0000-0000-0000-000000000000" {
			httpapi.WriteError(w, 400)
			return
		}
		before = pgtype.UUID{Bytes: *params.Before, Valid: true}
	}
	raw, err := a.queries.StockShipmentPage(r.Context(), queries.StockShipmentPageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item, BeforeID: before})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out []httpapi.StockShipment
	if json.Unmarshal(raw, &out) != nil || out == nil || len(out) > 100 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, s := range out {
		if !validShipment(s, store, item) {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Inventory) RecordStoreItemStockShipment(w http.ResponseWriter, r *http.Request, store, item int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 4096, []string{"requestId", "action", "quantity", "reference"}, []string{"shipmentId", "stockId", "branchId", "lotId", "untracked"})
	request, requestOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	action, actionOK := fields["action"].(string)
	reference, refOK := fields["reference"].(string)
	units, unitsOK := httpapi.ParseStrictInt32(fields["quantity"], 1, math.MaxInt32)
	if !ok || !requestOK || !actionOK || !refOK || !unitsOK || reference == "" || !httpapi.ValidTextField(reference, 120) || strings.TrimSpace(reference) != reference {
		httpapi.WriteError(w, 400)
		return
	}
	var shipment, stock, branch, lot pgtype.UUID
	untracked := false
	if action == "dispatch" {
		s, sok := httpapi.ParseCanonicalUUID(fields["stockId"])
		b, bok := httpapi.ParseCanonicalUUID(fields["branchId"])
		if !sok || !bok || len(fields) != 6 {
			httpapi.WriteError(w, 400)
			return
		}
		stock = pgtype.UUID{Bytes: s, Valid: true}
		branch = pgtype.UUID{Bytes: b, Valid: true}
	} else if action == "receive" || action == "return" || action == "loss" {
		id, idOK := httpapi.ParseCanonicalUUID(fields["shipmentId"])
		if !idOK || len(fields) < 5 {
			httpapi.WriteError(w, 400)
			return
		}
		if v, exists := fields["lotId"]; exists {
			id, ok := httpapi.ParseCanonicalUUID(v)
			if !ok {
				httpapi.WriteError(w, 400)
				return
			}
			lot = pgtype.UUID{Bytes: id, Valid: true}
		}
		if v, exists := fields["untracked"]; exists {
			flag, ok := v.(bool)
			if !ok || !flag || lot.Valid {
				httpapi.WriteError(w, 400)
				return
			}
			untracked = flag
		}
		if len(fields) != 5 && !lot.Valid && !untracked {
			httpapi.WriteError(w, 400)
			return
		}
		shipment = pgtype.UUID{Bytes: id, Valid: true}
	} else {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.RecordStockShipmentLot(r.Context(), queries.RecordStockShipmentLotParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
		RequestKey: pgtype.UUID{Bytes: request, Valid: true}, ShipmentKey: shipment, Stock: stock, Branch: branch, Action: action, Units: units, Reference: reference, Lot: lot, Untracked: untracked})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.StockShipment
	if json.Unmarshal(raw, &out) != nil || !validShipment(out, store, item) ||
		(action == "dispatch" && (out.Id != request || out.StockId != stock.Bytes || out.BranchId != branch.Bytes || out.Quantity != units || out.Reference != reference)) ||
		(shipment.Valid && out.Id != shipment.Bytes) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Inventory) GetStoreItemStockShipmentEvents(w http.ResponseWriter, r *http.Request, store, item int64, shipment uuid.UUID, params httpapi.GetStoreItemStockShipmentEventsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || shipment == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	var before pgtype.UUID
	if params.Before != nil {
		if *params.Before == uuid.Nil {
			httpapi.WriteError(w, 400)
			return
		}
		before = pgtype.UUID{Bytes: *params.Before, Valid: true}
	}
	raw, err := a.queries.StockShipmentEvents(r.Context(), queries.StockShipmentEventsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
		Shipment: pgtype.UUID{Bytes: shipment, Valid: true}, BeforeID: before})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out []httpapi.StockShipmentEvent
	if json.Unmarshal(raw, &out) != nil || out == nil || len(out) > 100 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, event := range out {
		if event.RequestId == uuid.Nil || event.Quantity < 1 || event.Reference == "" ||
			(event.LotId != nil && (*event.LotId == uuid.Nil || event.Untracked != nil || event.Action == "dispatch")) ||
			(event.Untracked != nil && (!*event.Untracked || event.Action == "dispatch")) {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, out)
}
