package inventory

import (
	"bytes"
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

type measuredPurchaseCommand struct {
	action, kind, supplierName, reference, reason, code, expiry string
	request, order, stock, supplier, branch                     uuid.UUID
	quantity                                                    int32
	epoch                                                       int64
}

func purchaseText(v any, max int) (string, bool) {
	s, ok := v.(string)
	return s, ok && s != "" && strings.TrimSpace(s) == s && httpapi.ValidTextField(s, max)
}

func parseMeasuredPurchase(raw []byte) (measuredPurchaseCommand, bool) {
	var c measuredPurchaseCommand
	var discriminator struct {
		Action string `json:"action"`
	}
	if json.Unmarshal(raw, &discriminator) != nil {
		return c, false
	}
	required := []string{"action", "kind", "requestId", "stockId", "quantity"}
	var nullable []string
	switch discriminator.Action {
	case "create":
		required = append(required, "supplierId", "supplier", "unitEpoch")
	case "receive", "receive_lot":
		required = append(required, "orderId", "reference", "branchId")
		nullable = append(nullable, "branchId")
		if discriminator.Action == "receive_lot" {
			required = append(required, "lotCode", "expiresOn")
			nullable = append(nullable, "expiresOn")
		}
	case "cancel":
		required = append(required, "orderId")
	case "reject":
		required = append(required, "orderId", "reference", "reason")
	default:
		return c, false
	}
	f, ok := httpapi.DecodeObjectFieldsWithOptionalNullable(bytes.NewReader(raw), 4096, required, nil, nullable)
	if !ok {
		return c, false
	}
	c.action = discriminator.Action
	c.kind, _ = f["kind"].(string)
	if measuredStockUnit(c.kind) == "" {
		return c, false
	}
	if c.request, ok = httpapi.ParseCanonicalUUID(f["requestId"]); !ok {
		return c, false
	}
	if c.stock, ok = httpapi.ParseCanonicalUUID(f["stockId"]); !ok {
		return c, false
	}
	if c.quantity, ok = httpapi.ParseStrictInt32(f["quantity"], 1, math.MaxInt32); !ok {
		return c, false
	}
	if c.action == "create" {
		if c.supplier, ok = httpapi.ParseCanonicalUUID(f["supplierId"]); !ok {
			return c, false
		}
		if c.supplierName, ok = purchaseText(f["supplier"], 120); !ok {
			return c, false
		}
		epoch, valid := f["unitEpoch"].(string)
		var err error
		c.epoch, err = strconv.ParseInt(epoch, 10, 64)
		return c, valid && replenishmentCount.MatchString(epoch) && err == nil && c.epoch >= 0
	}
	if c.order, ok = httpapi.ParseCanonicalUUID(f["orderId"]); !ok {
		return c, false
	}
	if c.action == "receive" || c.action == "receive_lot" || c.action == "reject" {
		if c.reference, ok = purchaseText(f["reference"], 120); !ok {
			return c, false
		}
	}
	if c.action == "reject" {
		if c.reason, ok = purchaseText(f["reason"], 240); !ok {
			return c, false
		}
	}
	if value := f["branchId"]; value != nil {
		if c.branch, ok = httpapi.ParseCanonicalUUID(value); !ok {
			return c, false
		}
	}
	if c.action == "receive_lot" {
		if c.code, ok = purchaseText(f["lotCode"], 80); !ok {
			return c, false
		}
		if f["expiresOn"] != nil {
			c.expiry, ok = f["expiresOn"].(string)
			if _, valid := lotDate(c.expiry); !ok || !valid {
				return c, false
			}
		}
	}
	return c, true
}

func (a Inventory) CommandStoreMeasuredPurchase(w http.ResponseWriter, r *http.Request, store, item int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	body, err := readMeasuredBody(r)
	c, valid := parseMeasuredPurchase(body)
	if err != nil || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	subj, request, stock, order := bundleUUID(subject), bundleUUID(c.request), bundleUUID(c.stock), bundleUUID(c.order)
	var raw []byte
	switch c.action {
	case "create":
		raw, err = a.queries.CreateMeasuredPurchase(r.Context(), queries.CreateMeasuredPurchaseParams{
			Subject: subj, TargetStore: store, TargetOffer: item, Kind: c.kind, RequestKey: request,
			Supplier: bundleUUID(c.supplier), SupplierName: c.supplierName, Units: c.quantity, Stock: stock, Epoch: c.epoch})
	case "receive", "receive_lot":
		p := queries.ReceiveMeasuredPurchaseParams{Subject: subj, TargetStore: store, TargetOffer: item,
			Kind: c.kind, OrderKey: order, RequestKey: request, Stock: stock, Units: c.quantity, Reference: c.reference}
		if c.branch != uuid.Nil {
			p.Branch = bundleUUID(c.branch)
		}
		if c.action == "receive_lot" {
			p.Code = pgtype.Text{String: c.code, Valid: true}
			if c.expiry != "" {
				d, _ := lotDate(c.expiry)
				p.Expiry = pgtype.Date{Time: d, Valid: true}
			}
		}
		raw, err = a.queries.ReceiveMeasuredPurchase(r.Context(), p)
	case "cancel":
		raw, err = a.queries.CancelMeasuredPurchase(r.Context(), queries.CancelMeasuredPurchaseParams{
			Subject: subj, TargetStore: store, TargetOffer: item, Kind: c.kind, OrderKey: order,
			RequestKey: request, Stock: stock, Units: c.quantity})
	case "reject":
		raw, err = a.queries.RejectMeasuredPurchase(r.Context(), queries.RejectMeasuredPurchaseParams{
			Subject: subj, TargetStore: store, TargetOffer: item, Kind: c.kind, OrderKey: order,
			RequestKey: request, Stock: stock, Units: c.quantity, Reference: c.reference, Reason: c.reason})
	}
	if !purchaseStatus(w, raw, err) {
		return
	}
	if c.action == "receive" {
		var result struct {
			Receipt json.RawMessage `json:"receipt"`
		}
		if json.Unmarshal(raw, &result) != nil {
			httpapi.WriteError(w, 503)
			return
		}
		raw = result.Receipt
	}
	if !validMeasuredPurchaseResult(raw, c, store, item) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, map[string]any{"action": c.action, "receipt": json.RawMessage(raw)})
}

func validMeasuredPurchaseResult(raw []byte, c measuredPurchaseCommand, store, item int64) bool {
	unit := measuredStockUnit(c.kind)
	switch c.action {
	case "create":
		var p httpapi.PurchaseOrder
		return json.Unmarshal(raw, &p) == nil && p.Id != uuid.Nil && p.RequestId == c.request &&
			p.StoreId == store && p.ItemId == item && p.StockId == c.stock && p.Quantity == c.quantity &&
			p.Unit == unit && p.Supplier == c.supplierName && p.SupplierId != nil && *p.SupplierId == c.supplier
	case "receive", "receive_lot":
		if c.action == "receive_lot" {
			var p httpapi.PurchaseLotReceipt
			if json.Unmarshal(raw, &p) != nil || !validPurchaseLot(p.Lot, item) || p.Lot.RequestId != c.request ||
				p.Lot.OrderId != c.order || p.Lot.StockId != c.stock || p.Lot.Quantity != c.quantity ||
				p.Lot.Reference != c.reference || p.Lot.LotCode != c.code ||
				(p.Lot.ExpiresOn == nil) != (c.expiry == "") ||
				(p.Lot.ExpiresOn != nil && *p.Lot.ExpiresOn != c.expiry) ||
				(p.Lot.BranchId == nil) != (c.branch == uuid.Nil) ||
				(p.Lot.BranchId != nil && *p.Lot.BranchId != c.branch) {
				return false
			}
			return validMeasuredPurchaseReceipt(p.Receipt, c, store, item, unit)
		}
		var receipt httpapi.StockReceipt
		return json.Unmarshal(raw, &receipt) == nil && validMeasuredPurchaseReceipt(receipt, c, store, item, unit)
	case "cancel":
		var p httpapi.PurchaseOrderCancellation
		return json.Unmarshal(raw, &p) == nil && p.RequestId == c.request && p.OrderId == c.order &&
			p.StockId == c.stock && p.Cancelled == c.quantity && !p.RecordedAt.IsZero()
	case "reject":
		var p httpapi.PurchaseDeliveryRejection
		return json.Unmarshal(raw, &p) == nil && p.RequestId == c.request && p.OrderId == c.order &&
			p.StockId == c.stock && p.Quantity == c.quantity && p.Reference == c.reference &&
			p.Reason == c.reason && !p.RecordedAt.IsZero()
	}
	return false
}

func validMeasuredPurchaseReceipt(p httpapi.StockReceipt, c measuredPurchaseCommand, store, item int64, unit string) bool {
	return p.RequestId == c.request && p.StoreId == store && p.ItemId == item && p.StockId == c.stock &&
		p.Quantity == c.quantity && p.Reference == c.reference && p.Unit == unit && p.AvailableBefore >= 0 &&
		int64(p.AvailableAfter) == int64(p.AvailableBefore)+int64(c.quantity) &&
		(p.BranchId == nil) == (c.branch == uuid.Nil) && (p.BranchId == nil || *p.BranchId == c.branch) &&
		(p.LocationStockId == nil) == (c.branch == uuid.Nil) &&
		(p.LocationStockId == nil || (*p.LocationStockId != uuid.Nil && *p.LocationStockId != c.stock))
}

func (a Inventory) ListStoreMeasuredPurchases(w http.ResponseWriter, r *http.Request, store, item int64, params httpapi.ListStoreMeasuredPurchasesParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	view, kind := string(params.View), string(params.Kind)
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || measuredStockUnit(kind) == "" ||
		(view != "orders" && view != "lots" && view != "rejections" && view != "receipts") ||
		(view == "rejections" || view == "receipts") != (params.OrderId != nil) ||
		(params.OrderId != nil && *params.OrderId == uuid.Nil) || (params.Before != nil && *params.Before == uuid.Nil) {
		httpapi.WriteError(w, 400)
		return
	}
	for key, values := range r.URL.Query() {
		if len(values) != 1 || (key != "kind" && key != "view" && key != "orderId" && key != "before") {
			httpapi.WriteError(w, 400)
			return
		}
	}
	p := queries.MeasuredPurchasePageParams{Subject: bundleUUID(subject), TargetStore: store,
		TargetOffer: item, Kind: kind, ViewName: view}
	if params.OrderId != nil {
		p.OrderKey = bundleUUID(*params.OrderId)
	}
	if params.Before != nil {
		p.BeforeID = bundleUUID(*params.Before)
	}
	raw, err := a.queries.MeasuredPurchasePage(r.Context(), p)
	if !purchaseStatus(w, raw, err) {
		return
	}
	var rows []json.RawMessage
	if json.Unmarshal(raw, &rows) != nil || rows == nil || len(rows) > 100 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, row := range rows {
		valid := false
		switch view {
		case "orders":
			var p httpapi.PurchaseOrderProgress
			valid = json.Unmarshal(row, &p) == nil && p.Id != uuid.Nil && p.RequestId != uuid.Nil &&
				p.StockId != uuid.Nil && p.StoreId == store && p.ItemId == item && p.Unit == measuredStockUnit(kind) &&
				p.SupplierId != nil && p.Quantity > 0 && p.Received >= 0 && p.Cancelled >= 0 &&
				int64(p.Received)+int64(p.Cancelled) <= int64(p.Quantity)
		case "lots":
			var p httpapi.PurchaseLot
			valid = json.Unmarshal(row, &p) == nil && validPurchaseLot(p, item)
		case "rejections":
			var p httpapi.PurchaseDeliveryRejection
			valid = json.Unmarshal(row, &p) == nil && p.OrderId == *params.OrderId && p.RequestId != uuid.Nil &&
				p.StockId != uuid.Nil && p.Quantity > 0 && p.Reference != "" && p.Reason != "" && !p.RecordedAt.IsZero()
		case "receipts":
			var p httpapi.PurchaseReceiptHistoryEntry
			valid = json.Unmarshal(row, &p) == nil && p.OrderId == *params.OrderId && p.RequestId != uuid.Nil &&
				p.StockId != uuid.Nil && p.StoreId == store && p.ItemId == item && p.Unit == measuredStockUnit(kind) &&
				p.Quantity > 0 && p.Reference != "" && !p.RecordedAt.IsZero() &&
				(p.BranchId == nil) == (p.BranchName == nil)
		}
		if !valid {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, map[string]any{"view": view, "records": json.RawMessage(raw)})
}
