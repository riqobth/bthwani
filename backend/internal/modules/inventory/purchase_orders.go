package inventory

import (
	"encoding/json"
	"math"
	"net/http"
	"strconv"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func purchaseStatus(w http.ResponseWriter, raw []byte, err error) bool {
	if err != nil {
		httpapi.WriteError(w, 503)
		return false
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return false
	case "404":
		httpapi.WriteError(w, 404)
		return false
	case "409":
		httpapi.WriteError(w, 409)
		return false
	}
	return true
}

func (a Inventory) CreateStoreItemPurchaseOrder(w http.ResponseWriter, r *http.Request, store, item int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 4096, []string{"requestId", "supplier", "quantity"}, []string{"supplierId", "reviewedStockId", "reviewedUnitEpoch"})
	request, requestOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	supplier, supplierOK := fields["supplier"].(string)
	units, unitsOK := httpapi.ParseStrictInt32(fields["quantity"], 1, math.MaxInt32)
	if !ok || !requestOK || !supplierOK || supplier == "" || !httpapi.ValidTextField(supplier, 120) || strings.TrimSpace(supplier) != supplier || !unitsOK {
		httpapi.WriteError(w, 400)
		return
	}
	var raw []byte
	var err error
	var supplierID uuid.UUID
	if value, present := fields["reviewedStockId"]; present {
		stock, stockOK := httpapi.ParseCanonicalUUID(value)
		epochText, textOK := fields["reviewedUnitEpoch"].(string)
		epoch, epochErr := strconv.ParseInt(epochText, 10, 64)
		supplierID, supplierOK := httpapi.ParseCanonicalUUID(fields["supplierId"])
		if !stockOK || !textOK || !replenishmentCount.MatchString(epochText) || epochErr != nil ||
			epoch < 0 || !supplierOK {
			httpapi.WriteError(w, 400)
			return
		}
		raw, err = a.queries.CreateReviewedPurchase(r.Context(), queries.CreateReviewedPurchaseParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
			RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Supplier: pgtype.UUID{Bytes: supplierID, Valid: true},
			SupplierName: supplier, Units: units, ExpectedStock: pgtype.UUID{Bytes: stock, Valid: true}, ExpectedEpoch: epoch,
		})
		if !purchaseStatus(w, raw, err) {
			return
		}
		var out httpapi.PurchaseOrder
		if json.Unmarshal(raw, &out) != nil || out.SupplierId == nil || *out.SupplierId != supplierID ||
			out.StoreId != store || out.ItemId != item || out.RequestId != request || out.StockId != stock ||
			out.Supplier != supplier || out.Quantity != units || out.Id == uuid.Nil || out.Unit == "" {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, out)
		return
	}
	if _, present := fields["reviewedUnitEpoch"]; present {
		httpapi.WriteError(w, 400)
		return
	}
	if value, present := fields["supplierId"]; present {
		var valid bool
		supplierID, valid = httpapi.ParseCanonicalUUID(value)
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		raw, err = a.queries.CreateSupplierPurchase(r.Context(), queries.CreateSupplierPurchaseParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
			RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Supplier: pgtype.UUID{Bytes: supplierID, Valid: true}, Name: supplier, Units: units})
	} else {
		raw, err = a.queries.CreatePurchaseOrder(r.Context(), queries.CreatePurchaseOrderParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
			RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Supplier: supplier, Units: units})
	}
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.PurchaseOrder
	if json.Unmarshal(raw, &out) != nil || (supplierID != uuid.Nil && (out.SupplierId == nil || *out.SupplierId != supplierID)) || (supplierID == uuid.Nil && out.SupplierId != nil) || out.StoreId != store || out.ItemId != item || out.RequestId != request || out.Supplier != supplier || out.Quantity != units || !httpapi.ValidSafeID(out.ItemId) || out.Id.String() == "00000000-0000-0000-0000-000000000000" || out.StockId.String() == "00000000-0000-0000-0000-000000000000" || out.Unit == "" {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Inventory) ListStoreItemPurchaseOrders(w http.ResponseWriter, r *http.Request, store, item int64, params httpapi.ListStoreItemPurchaseOrdersParams) {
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
		if *params.Before == uuid.Nil {
			httpapi.WriteError(w, 400)
			return
		}
		before = pgtype.UUID{Bytes: *params.Before, Valid: true}
	}
	raw, err := a.queries.PurchaseOrderPage(r.Context(), queries.PurchaseOrderPageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item, BeforeID: before})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out []httpapi.PurchaseOrderProgress
	if json.Unmarshal(raw, &out) != nil || out == nil || len(out) > 100 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, p := range out {
		if p.StoreId != store || p.ItemId != item || p.Quantity < 1 || p.Received < 0 || p.Cancelled < 0 ||
			int64(p.Received)+int64(p.Cancelled) > int64(p.Quantity) {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Inventory) ReceiveStoreItemPurchaseOrder(w http.ResponseWriter, r *http.Request, store, item int64, order uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || !httpapi.ValidJSONContentType(r) || order.String() == "00000000-0000-0000-0000-000000000000" {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 4096, []string{"requestId", "stockId", "quantity", "reference"}, []string{"branchId"})
	request, requestOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	stock, stockOK := httpapi.ParseCanonicalUUID(fields["stockId"])
	units, unitsOK := httpapi.ParseStrictInt32(fields["quantity"], 1, math.MaxInt32)
	reference, refOK := fields["reference"].(string)
	branchValue, branchPresent := fields["branchId"]
	branch, branchOK := httpapi.ParseCanonicalUUID(branchValue)
	if !ok || !requestOK || !stockOK || !unitsOK || !refOK || reference == "" || !httpapi.ValidTextField(reference, 120) || strings.TrimSpace(reference) != reference || (branchPresent && !branchOK) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReceivePurchaseOrder(r.Context(), queries.ReceivePurchaseOrderParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
		OrderKey: pgtype.UUID{Bytes: order, Valid: true}, RequestKey: pgtype.UUID{Bytes: request, Valid: true},
		Stock: pgtype.UUID{Bytes: stock, Valid: true}, Branch: pgtype.UUID{Bytes: branch, Valid: branchPresent}, Units: units, Reference: reference})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var receipt httpapi.StockReceipt
	if json.Unmarshal(raw, &receipt) != nil || receipt.RequestId != request || receipt.StockId != stock || receipt.StoreId != store || receipt.ItemId != item ||
		receipt.Quantity != units || receipt.Reference != reference || branchPresent != (receipt.BranchId != nil) || branchPresent != (receipt.LocationStockId != nil) ||
		(branchPresent && (*receipt.BranchId != branch || *receipt.LocationStockId == stock)) || receipt.AvailableBefore < 0 || int64(receipt.AvailableAfter) != int64(receipt.AvailableBefore)+int64(units) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, receipt)
}

func (a Inventory) CancelStoreItemPurchaseOrder(w http.ResponseWriter, r *http.Request, store, item int64, order uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || order == uuid.Nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 4096, []string{"requestId", "stockId", "quantity"}, nil)
	request, requestOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	stock, stockOK := httpapi.ParseCanonicalUUID(fields["stockId"])
	quantity, quantityOK := httpapi.ParseStrictInt32(fields["quantity"], 1, math.MaxInt32)
	if !ok || !requestOK || !stockOK || !quantityOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CancelPurchaseOrder(r.Context(), queries.CancelPurchaseOrderParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, TargetOffer: item,
		OrderKey: pgtype.UUID{Bytes: order, Valid: true}, RequestKey: pgtype.UUID{Bytes: request, Valid: true},
		TargetStock:   pgtype.UUID{Bytes: stock, Valid: true},
		ExpectedUnits: quantity,
	})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.PurchaseOrderCancellation
	if json.Unmarshal(raw, &out) != nil || out.RequestId != request || out.OrderId != order || out.StockId != stock ||
		out.Cancelled != quantity || out.RecordedAt.IsZero() {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
