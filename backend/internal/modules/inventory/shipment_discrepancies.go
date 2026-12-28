package inventory

import (
	"encoding/json"
	"math"
	"net/http"
	"strconv"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validPositiveDecimalString(s string) bool {
	n, err := strconv.ParseInt(s, 10, 64)
	return err == nil && n > 0 && strconv.FormatInt(n, 10) == s
}

func validDiscrepancy(d httpapi.StockShipmentDiscrepancy, store, item int64, shipment uuid.UUID) bool {
	if d.Id == uuid.Nil || d.ShipmentId != shipment || d.StoreId != store || d.ItemId != item {
		return false
	}
	if d.Kind != httpapi.StockShipmentDiscrepancyKindShort && d.Kind != httpapi.StockShipmentDiscrepancyKindDamaged && d.Kind != httpapi.StockShipmentDiscrepancyKindOver {
		return false
	}
	if d.Quantity < 1 || d.Reason == "" || !httpapi.ValidTextField(d.Reason, 240) || strings.TrimSpace(d.Reason) != d.Reason {
		return false
	}
	if !validPositiveDecimalString(d.ReportedBy) || d.ReportedAt.IsZero() {
		return false
	}
	if d.LotId != nil && *d.LotId == uuid.Nil {
		return false
	}
	if d.Untracked != nil && !*d.Untracked {
		return false
	}
	if d.Kind == httpapi.StockShipmentDiscrepancyKindOver && (d.LotId != nil || d.Untracked != nil) {
		return false
	}
	if d.LotId != nil && d.Untracked != nil {
		return false
	}
	switch d.Status {
	case httpapi.StockShipmentDiscrepancyStatusPendingReview:
		if d.ReviewedBy != nil || d.ReviewedAt != nil || d.ReviewNote != nil || d.ShipmentEventId != nil || d.MovementId != nil {
			return false
		}
	case httpapi.StockShipmentDiscrepancyStatusApproved, httpapi.StockShipmentDiscrepancyStatusRejected:
		if d.ReviewedBy == nil || !validPositiveDecimalString(*d.ReviewedBy) ||
			d.ReviewedAt == nil || d.ReviewedAt.IsZero() ||
			d.ReviewNote == nil || *d.ReviewNote == "" || !httpapi.ValidTextField(*d.ReviewNote, 240) || strings.TrimSpace(*d.ReviewNote) != *d.ReviewNote {
			return false
		}
		if d.ShipmentEventId != nil && *d.ShipmentEventId == uuid.Nil {
			return false
		}
		if d.MovementId != nil && !validPositiveDecimalString(*d.MovementId) {
			return false
		}
	default:
		return false
	}
	return true
}

func (a Inventory) ListStoreItemStockShipmentDiscrepancies(w http.ResponseWriter, r *http.Request, store, item int64, shipment uuid.UUID, params httpapi.ListStoreItemStockShipmentDiscrepanciesParams) {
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
	raw, err := a.queries.ListShipmentDiscrepancies(r.Context(), queries.ListShipmentDiscrepanciesParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore: store,
		TargetOffer: item,
		Shipment:    pgtype.UUID{Bytes: shipment, Valid: true},
		BeforeID:    before,
	})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out []httpapi.StockShipmentDiscrepancy
	if json.Unmarshal(raw, &out) != nil || out == nil || len(out) > 100 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, d := range out {
		if !validDiscrepancy(d, store, item, shipment) {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Inventory) ReportStoreItemStockShipmentDiscrepancy(w http.ResponseWriter, r *http.Request, store, item int64, shipment uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || shipment == uuid.Nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 4096,
		[]string{"requestId", "kind", "quantity", "reason"},
		[]string{"lotId", "untracked"},
	)
	request, requestOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	kind, kindOK := fields["kind"].(string)
	units, unitsOK := httpapi.ParseStrictInt32(fields["quantity"], 1, math.MaxInt32)
	reason, reasonOK := fields["reason"].(string)
	if !ok || !requestOK || !kindOK || !unitsOK || !reasonOK ||
		(kind != "short" && kind != "damaged" && kind != "over") ||
		reason == "" || !httpapi.ValidTextField(reason, 240) || strings.TrimSpace(reason) != reason {
		httpapi.WriteError(w, 400)
		return
	}
	var lot pgtype.UUID
	untracked := false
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
		if !ok || (lot.Valid && flag) {
			httpapi.WriteError(w, 400)
			return
		}
		untracked = flag
	}
	if kind == "over" && (lot.Valid || untracked) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReportShipmentDiscrepancy(r.Context(), queries.ReportShipmentDiscrepancyParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore: store,
		TargetOffer: item,
		Shipment:    pgtype.UUID{Bytes: shipment, Valid: true},
		RequestKey:  pgtype.UUID{Bytes: request, Valid: true},
		Kind:        kind,
		Units:       units,
		Reason:      reason,
		Lot:         lot,
		Untracked:   untracked,
	})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.StockShipmentDiscrepancy
	if json.Unmarshal(raw, &out) != nil || !validDiscrepancy(out, store, item, shipment) || out.Id != request {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 201, out)
}

func (a Inventory) ReviewStoreItemStockShipmentDiscrepancy(w http.ResponseWriter, r *http.Request, store, item int64, shipment, discrepancy uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || shipment == uuid.Nil || discrepancy == uuid.Nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "decision", "reviewNote")
	request, requestOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	decision, decisionOK := fields["decision"].(string)
	note, noteOK := fields["reviewNote"].(string)
	if !ok || !requestOK || !decisionOK || !noteOK ||
		(decision != "approve" && decision != "reject") ||
		note == "" || !httpapi.ValidTextField(note, 240) || strings.TrimSpace(note) != note {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReviewShipmentDiscrepancy(r.Context(), queries.ReviewShipmentDiscrepancyParams{
		Subject:       pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore:   store,
		TargetOffer:   item,
		Shipment:      pgtype.UUID{Bytes: shipment, Valid: true},
		DiscrepancyID: pgtype.UUID{Bytes: discrepancy, Valid: true},
		RequestKey:    pgtype.UUID{Bytes: request, Valid: true},
		Decision:      decision,
		ReviewNote:    note,
	})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.StockShipmentDiscrepancy
	if json.Unmarshal(raw, &out) != nil || !validDiscrepancy(out, store, item, shipment) || out.Id != discrepancy {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
