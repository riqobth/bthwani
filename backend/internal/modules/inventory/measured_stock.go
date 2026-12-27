package inventory

import (
	"bytes"
	"encoding/json"
	"io"
	"math"
	"net/http"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func measuredStockUnit(kind string) string {
	switch kind {
	case "mass":
		return "غ"
	case "volume":
		return "مل"
	case "length":
		return "مم"
	}
	return ""
}

// Read both the location balances and the selected location's authoritative count basis.
func (a Inventory) GetStoreVariableOfferStock(w http.ResponseWriter, r *http.Request, store, item int64, params httpapi.GetStoreVariableOfferStockParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) ||
		(params.StockId != nil && *params.StockId == uuid.Nil) || (params.After != nil && (*params.After == uuid.Nil || params.StockId == nil)) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.MeasuredStockLocations(r.Context(), queries.MeasuredStockLocationsParams{
		Subject: bundleUUID(subject), TargetStore: store, TargetOffer: item})
	if !purchaseStatus(w, raw, err) {
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var loc httpapi.MeasuredStockLocations
	if json.Unmarshal(raw, &loc) != nil || loc.StoreId != store || loc.ItemId != item || loc.StockId == uuid.Nil ||
		measuredStockUnit(string(loc.Kind)) == "" || loc.Unit != measuredStockUnit(string(loc.Kind)) || loc.BaseUnit != loc.Unit ||
		loc.BasisBase != 1000 || loc.Branches == nil || loc.AvailableQty < 0 || !validCountMovementText(loc.Revision) {
		httpapi.WriteError(w, 503)
		return
	}
	stock := loc.StockId
	var branch *uuid.UUID
	if params.StockId != nil {
		stock = *params.StockId
		if stock != loc.StockId {
			for _, b := range loc.Branches {
				if b.CountBasis != nil && b.CountBasis.StockId == stock {
					v := b.Id
					branch = &v
					break
				}
			}
			if branch == nil {
				httpapi.WriteError(w, 404)
				return
			}
		}
	}
	var after pgtype.UUID
	if params.After != nil {
		after = bundleUUID(*params.After)
	}
	page, err := a.queries.OwnerLotCountPage(r.Context(), queries.OwnerLotCountPageParams{
		Subject: bundleUUID(subject), TargetStore: store, TargetOffer: item, Stock: bundleUUID(stock), AfterID: after})
	if !purchaseStatus(w, page, err) {
		return
	}
	var count httpapi.StockLotCountPage
	if json.Unmarshal(page, &count) != nil || count.StockId != stock || count.Unit != loc.Unit ||
		count.Lots == nil || len(count.Lots) > 100 || (count.BranchId == nil) != (branch == nil) ||
		(branch != nil && *count.BranchId != *branch) || count.Untracked.Available < 0 || !validCountHeld(count.Untracked.Held) ||
		!validCountMovementText(count.ExpectedMovement) {
		httpapi.WriteError(w, 503)
		return
	}
	previous := ""
	if params.After != nil {
		previous = params.After.String()
	}
	for _, lot := range count.Lots {
		if lot.LotId == uuid.Nil || lot.LotId.String() <= previous || lot.Code == "" || lot.Unit != loc.Unit || lot.Available < 0 || !validCountHeld(lot.Held) {
			httpapi.WriteError(w, 503)
			return
		}
		previous = lot.LotId.String()
	}
	if count.Next != nil && (len(count.Lots) != 100 || count.Next.String() != previous) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, httpapi.MeasuredStockView{Locations: loc, CountPage: count})
}

type measuredCommand struct {
	action, kind                               string
	request, stock, branch, lot                uuid.UUID
	units, physical, expectedQty               int32
	expected                                   int64
	reference, code, expiry, reason, direction string
}

func parseMeasuredCommand(raw []byte) (measuredCommand, bool) {
	var c measuredCommand
	// The strict decoder below rejects duplicate keys, unknown fields and trailing data.
	var discriminator struct {
		Action string `json:"action"`
	}
	if json.Unmarshal(raw, &discriminator) != nil {
		return c, false
	}
	required := []string{"action", "kind", "requestId"}
	nullable := []string{}
	switch discriminator.Action {
	case "receive":
		required = append(required, "stockId", "quantity", "reference")
	case "receive_lot":
		required = append(required, "stockId", "quantity", "reference", "code", "expiresOn")
		nullable = append(nullable, "expiresOn")
	case "transfer":
		required = append(required, "branchId", "direction", "quantity", "revision")
	case "count_central":
		required = append(required, "stockId", "expectedMovement", "physicalQty", "reason")
	case "count_branch":
		required = append(required, "stockId", "branchId", "expectedMovement", "physicalQty", "reason")
	case "adjust_lot":
		required = append(required, "stockId", "lotId", "expectedQuantity", "quantity", "reason")
	case "count_lot":
		required = append(required, "stockId", "lotId", "expectedMovement", "physicalQty", "reason")
		nullable = append(nullable, "lotId")
	default:
		return c, false
	}
	f, ok := httpapi.DecodeObjectFieldsWithOptionalNullable(bytes.NewReader(raw), 4096, required, nil, nullable)
	if !ok {
		return c, false
	}
	c.action = discriminator.Action
	c.kind, _ = f["kind"].(string)
	c.request, ok = httpapi.ParseCanonicalUUID(f["requestId"])
	if !ok || measuredStockUnit(c.kind) == "" {
		return c, false
	}
	if v, present := f["stockId"]; present {
		c.stock, ok = httpapi.ParseCanonicalUUID(v)
		if !ok {
			return c, false
		}
	}
	if v, present := f["branchId"]; present {
		c.branch, ok = httpapi.ParseCanonicalUUID(v)
		if !ok {
			return c, false
		}
	}
	if v, present := f["lotId"]; present && v != nil {
		c.lot, ok = httpapi.ParseCanonicalUUID(v)
		if !ok {
			return c, false
		}
	}
	if v, present := f["quantity"]; present {
		c.units, ok = httpapi.ParseStrictInt32(v, 1, math.MaxInt32)
		if !ok {
			return c, false
		}
	}
	if v, present := f["physicalQty"]; present {
		c.physical, ok = httpapi.ParseStrictInt32(v, 0, math.MaxInt32)
		if !ok {
			return c, false
		}
	}
	if v, present := f["expectedQuantity"]; present {
		c.expectedQty, ok = httpapi.ParseStrictInt32(v, 1, math.MaxInt32)
		if !ok || c.units > c.expectedQty {
			return c, false
		}
	}
	if v, present := f["expectedMovement"]; present {
		c.expected, ok = validCountMovementValue(v)
		if !ok {
			return c, false
		}
	}
	if v, present := f["revision"]; present {
		c.expected, ok = validCountMovementValue(v)
		if !ok {
			return c, false
		}
	}
	if v, present := f["reference"]; present {
		c.reference, ok = v.(string)
		if !ok || c.reference == "" || !httpapi.ValidTextField(c.reference, 120) {
			return c, false
		}
	}
	if v, present := f["code"]; present {
		c.code, ok = v.(string)
		if !ok || c.code == "" || !httpapi.ValidTextField(c.code, 80) {
			return c, false
		}
	}
	if v := f["expiresOn"]; v != nil {
		c.expiry, ok = v.(string)
		if !ok {
			return c, false
		}
		if _, ok = lotDate(c.expiry); !ok {
			return c, false
		}
	}
	if v, present := f["direction"]; present {
		c.direction, ok = v.(string)
		if !ok || (c.direction != "to_branch" && c.direction != "from_branch") {
			return c, false
		}
	}
	if v, present := f["reason"]; present {
		c.reason, ok = v.(string)
		if !ok || c.reason == "" || !httpapi.ValidTextField(c.reason, 240) {
			return c, false
		}
		if c.action == "adjust_lot" && c.reason != "expired" && c.reason != "damaged" && c.reason != "count_difference" {
			return c, false
		}
	}
	return c, true
}

func validCountMovementValue(v any) (int64, bool) {
	s, ok := v.(string)
	if !ok {
		return 0, false
	}
	return validCountMovement(s)
}

func (a Inventory) CommandStoreVariableOfferStock(w http.ResponseWriter, r *http.Request, store, item int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	// Preserve duplicate fields for the strict parser.
	body, err := readMeasuredBody(r)
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	c, ok := parseMeasuredCommand(body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	subj, req, stock := bundleUUID(subject), bundleUUID(c.request), bundleUUID(c.stock)
	var raw []byte
	switch c.action {
	case "receive":
		raw, err = a.queries.ReceiveMeasuredStock(r.Context(), queries.ReceiveMeasuredStockParams{Subject: subj, TargetStore: store, TargetOffer: item, Kind: c.kind, RequestKey: req, Stock: stock, Units: c.units, Reference: c.reference})
	case "receive_lot":
		var expiry pgtype.Date
		if c.expiry != "" {
			d, _ := lotDate(c.expiry)
			expiry = pgtype.Date{Time: d, Valid: true}
		}
		raw, err = a.queries.ReceiveMeasuredLot(r.Context(), queries.ReceiveMeasuredLotParams{Subject: subj, TargetStore: store, TargetOffer: item, Kind: c.kind, RequestKey: req, Stock: stock, Units: c.units, Reference: c.reference, Code: c.code, Expiry: expiry})
	case "transfer":
		raw, err = a.queries.TransferMeasuredBranchStock(r.Context(), queries.TransferMeasuredBranchStockParams{Subject: subj, TargetStore: store, TargetOffer: item, Kind: c.kind, RequestKey: req, Branch: bundleUUID(c.branch), Flow: c.direction, Units: c.units, Expected: c.expected})
	case "adjust_lot":
		raw, err = a.queries.AdjustMeasuredStockLot(r.Context(), queries.AdjustMeasuredStockLotParams{Subject: subj, TargetStore: store, TargetOffer: item, Kind: c.kind, RequestKey: req, Stock: stock, Lot: bundleUUID(c.lot), Expected: c.expectedQty, Units: c.units, Reason: c.reason})
	default:
		var branch, lot pgtype.UUID
		if c.branch != uuid.Nil {
			branch = bundleUUID(c.branch)
		}
		if c.lot != uuid.Nil {
			lot = bundleUUID(c.lot)
		}
		raw, err = a.queries.ApproveMeasuredStockCount(r.Context(), queries.ApproveMeasuredStockCountParams{Subject: subj, TargetStore: store, TargetOffer: item, Kind: c.kind, RequestKey: req, Stock: stock, Branch: branch, Lot: lot, LotCount: c.action == "count_lot", Expected: c.expected, Physical: c.physical, Reason: c.reason})
	}
	if !purchaseStatus(w, raw, err) {
		return
	}
	if !validMeasuredReceipt(raw, c, store, item) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, map[string]any{"action": c.action, "receipt": json.RawMessage(raw)})
}

func validMeasuredReceipt(raw []byte, c measuredCommand, store, item int64) bool {
	unit := measuredStockUnit(c.kind)
	switch c.action {
	case "receive", "receive_lot":
		var receipt httpapi.StockReceipt
		if c.action == "receive_lot" {
			var lot struct {
				RequestId, StockId uuid.UUID
				Code, Unit         string
				ExpiresOn          *string
				Quantity           int32
			}
			var result struct {
				Receipt json.RawMessage
				Lot     json.RawMessage
			}
			if json.Unmarshal(raw, &result) != nil || json.Unmarshal(result.Lot, &lot) != nil || lot.RequestId != c.request || lot.StockId != c.stock || lot.Code != c.code || lot.Quantity != c.units || lot.Unit != unit {
				return false
			}
			if (lot.ExpiresOn == nil) != (c.expiry == "") || (lot.ExpiresOn != nil && *lot.ExpiresOn != c.expiry) {
				return false
			}
			raw = result.Receipt
		}
		return json.Unmarshal(raw, &receipt) == nil && receipt.RequestId == c.request && receipt.StockId == c.stock && receipt.StoreId == store && receipt.ItemId == item &&
			receipt.Quantity == c.units && receipt.Reference == c.reference && receipt.Unit == unit && receipt.BranchId == nil && receipt.LocationStockId == nil &&
			receipt.AvailableBefore >= 0 && int64(receipt.AvailableBefore)+int64(c.units) == int64(receipt.AvailableAfter)
	case "transfer":
		var v httpapi.StockTransferReceipt
		return json.Unmarshal(raw, &v) == nil && v.RequestId == c.request && v.StoreId == store && v.ItemId == item && v.StockId != uuid.Nil && v.BranchId == c.branch &&
			string(v.Direction) == c.direction && v.Quantity == c.units && v.Unit == unit && v.AvailableAfter >= 0 && v.BranchAvailableAfter >= 0 && v.BranchName != "" && validCountMovementText(v.Revision)
	case "adjust_lot":
		var v httpapi.StockLotAdjustmentReceipt
		return json.Unmarshal(raw, &v) == nil && v.RequestId == c.request && v.StoreId == store && v.ItemId == item && v.StockId == c.stock && v.LotId == c.lot &&
			v.Quantity == c.units && string(v.Reason) == c.reason && v.Remaining == c.expectedQty-c.units
	case "count_lot":
		var v httpapi.StockLotCountReceipt
		return json.Unmarshal(raw, &v) == nil && v.RequestId == c.request && v.StoreId == store && v.ItemId == item && v.StockId == c.stock &&
			(v.LotId == nil) == (c.lot == uuid.Nil) && (v.LotId == nil || *v.LotId == c.lot) && v.ExpectedMovement == formatMovement(c.expected) &&
			v.PhysicalQty == c.physical && v.Unit == unit && v.Held >= 0 && v.AvailableBefore >= 0 && int64(v.AvailableAfter)+int64(v.Held) == int64(c.physical) &&
			validCountEvidence(pgtype.Text{String: c.reason, Valid: true}, v.Reason, v.DifferenceQty, v.ApprovedBy, c.physical, v.AvailableBefore, v.Held)
	default:
		var v httpapi.StockCountReceipt
		return json.Unmarshal(raw, &v) == nil && v.RequestId == c.request && v.StoreId == store && v.ItemId == item && v.StockId == c.stock &&
			(v.BranchId == nil) == (c.branch == uuid.Nil) && (v.BranchId == nil || *v.BranchId == c.branch) && v.ExpectedMovement == formatMovement(c.expected) &&
			v.PhysicalQty == c.physical && v.Unit == unit && v.HeldQty >= 0 && v.AvailableBefore >= 0 && int64(v.AvailableAfter)+int64(v.HeldQty) == int64(c.physical) &&
			validCountEvidence(pgtype.Text{String: c.reason, Valid: true}, v.Reason, v.DifferenceQty, v.ApprovedBy, c.physical, v.AvailableBefore, v.HeldQty)
	}
}

func readMeasuredBody(r *http.Request) ([]byte, error) {
	b, err := io.ReadAll(io.LimitReader(r.Body, 4097))
	if err != nil || len(b) > 4096 {
		return nil, io.ErrUnexpectedEOF
	}
	return b, nil
}
func formatMovement(n int64) string { return strconv.FormatInt(n, 10) }
