package main

import (
	"bytes"
	"context"
	"errors"
	"io"
	"net/http"
	"strconv"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/queries"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeCreateOrder(body io.Reader) (httpapi.CreateOrderInput, []int64, []int32, bool) {
	var out httpapi.CreateOrderInput
	fields, ok := httpapi.DecodeObjectFields(body, 65536, "requestId", "storeId", "items")
	if !ok {
		return out, nil, nil, false
	}
	reqStr, okR := fields["requestId"].(string)
	reqID, err := uuid.Parse(reqStr)
	storeID, okS := httpapi.ParseStrictInt64(fields["storeId"], 1, 9007199254740991)
	rawItems, okI := fields["items"].([]any)
	if !okR || err != nil || reqID == uuid.Nil || len(reqStr) != 36 || !okS || !okI || len(rawItems) < 1 || len(rawItems) > 50 {
		return out, nil, nil, false
	}

	items := make([]httpapi.OrderItemInput, 0, len(rawItems))
	itemIDs := make([]int64, 0, len(rawItems))
	quantities := make([]int32, 0, len(rawItems))
	seen := make(map[int64]struct{}, len(rawItems))

	for _, entry := range rawItems {
		obj, ok := entry.(map[string]any)
		_, reviewed := obj["expected"]
		if !ok || (!reviewed && len(obj) != 2) || (reviewed && len(obj) != 3) || (len(items) > 0 && reviewed != (items[0].Expected != nil)) {
			return out, nil, nil, false
		}
		var expected *httpapi.ExpectedOffer
		if reviewed {
			e, ok := obj["expected"].(map[string]any)
			if !ok || len(e) != 4 {
				return out, nil, nil, false
			}
			title, _ := e["title"].(string)
			unit, _ := e["unit"].(string)
			currency, _ := e["currency"].(string)
			price, ok := httpapi.ParseStrictInt64(e["priceMinor"], 1, 9007199254740991)
			if !ok || !httpapi.ValidCurrencyCodeSyntax(currency) || title == "" || !httpapi.ValidTextField(title, 120) || unit == "" || !httpapi.ValidTextField(unit, 40) {
				return out, nil, nil, false
			}
			expected = &httpapi.ExpectedOffer{Title: title, Unit: unit, Currency: currency, PriceMinor: price}
		}
		itemID, okID := httpapi.ParseStrictInt64(obj["itemId"], 1, 9007199254740991)
		qty, okQ := httpapi.ParseStrictInt32(obj["quantity"], 1, 10000)
		if !okID || !okQ {
			return out, nil, nil, false
		}
		if _, dup := seen[itemID]; dup {
			return out, nil, nil, false
		}
		seen[itemID] = struct{}{}
		items = append(items, httpapi.OrderItemInput{ItemId: itemID, Quantity: qty, Expected: expected})
		itemIDs = append(itemIDs, itemID)
		quantities = append(quantities, qty)
	}

	return httpapi.CreateOrderInput{
		RequestId: reqID,
		StoreId:   storeID,
		Items:     items,
	}, itemIDs, quantities, true
}

func decodeOrderCancel(body io.Reader) (int64, bool) {
	raw, err := io.ReadAll(io.LimitReader(body, 4097))
	if err != nil || len(raw) > 4096 || !utf8.Valid(raw) {
		return 0, false
	}
	f, ok := httpapi.DecodeStringFields(bytes.NewReader(raw), 4096, "revision")
	if !ok {
		return 0, false
	}
	rev, err := strconv.ParseInt(f["revision"], 10, 64)
	if err != nil || rev < 1 || strconv.FormatInt(rev, 10) != f["revision"] {
		return 0, false
	}
	return rev, true
}

func decodeOrderTransition(body io.Reader) (httpapi.OrderTransitionInputAction, int64, bool) {
	return httpapi.DecodeRevisionAction[httpapi.OrderTransitionInputAction](body)
}

func buildOrder(id, storeID int64, status, currency, delivery string, totalMinor, revision int64, lines []httpapi.OrderLineItem) httpapi.Order {
	if lines == nil {
		lines = []httpapi.OrderLineItem{}
	}
	order := httpapi.Order{
		Id:         id,
		StoreId:    storeID,
		Status:     httpapi.OrderStatus(status),
		Currency:   currency,
		TotalMinor: totalMinor,
		Revision:   strconv.FormatInt(revision, 10),
		Items:      lines,
	}
	if delivery != "" {
		stage := httpapi.DeliveryStatus(delivery)
		order.DeliveryStatus = &stage
	}
	return order
}

func (a api) loadCustomerOrder(ctx context.Context, subj pgtype.UUID, id int64) (httpapi.Order, error) {
	o, err := a.commerceQueries.GetCustomerOrder(ctx, commercequeries.GetCustomerOrderParams{ProviderSubject: subj, ID: id})
	if err != nil {
		return httpapi.Order{}, err
	}
	rows, err := a.commerceQueries.ListCustomerOrderItems(ctx, commercequeries.ListCustomerOrderItemsParams{ProviderSubject: subj, OrderID: id})
	if err != nil {
		return httpapi.Order{}, err
	}
	lines := make([]httpapi.OrderLineItem, 0, len(rows))
	for _, v := range rows {
		lines = append(lines, httpapi.OrderLineItem{
			ItemId:         v.ItemID,
			Title:          v.Title,
			Unit:           v.Unit,
			UnitPriceMinor: v.UnitPriceMinor,
			Quantity:       v.Quantity,
			LineTotalMinor: v.LineTotalMinor,
		})
	}
	order := buildOrder(o.ID, o.StoreID, o.Status, o.Currency, o.DeliveryStatus, o.TotalMinor, o.Revision, lines)
	payment := httpapi.OrderPaymentStatus(o.PaymentStatus)
	order.PaymentStatus = &payment
	return order, nil
}

func (a api) loadStoreOrder(ctx context.Context, subj pgtype.UUID, storeID, orderID int64) (httpapi.Order, error) {
	o, err := a.commerceQueries.GetStoreOrder(ctx, commercequeries.GetStoreOrderParams{ProviderSubject: subj, StoreID: storeID, ID: orderID})
	if err != nil {
		return httpapi.Order{}, err
	}
	rows, err := a.commerceQueries.ListStoreOrderItems(ctx, commercequeries.ListStoreOrderItemsParams{ProviderSubject: subj, StoreID: storeID, OrderID: orderID})
	if err != nil {
		return httpapi.Order{}, err
	}
	lines := make([]httpapi.OrderLineItem, 0, len(rows))
	for _, v := range rows {
		lines = append(lines, httpapi.OrderLineItem{
			ItemId:         v.ItemID,
			Title:          v.Title,
			Unit:           v.Unit,
			UnitPriceMinor: v.UnitPriceMinor,
			Quantity:       v.Quantity,
			LineTotalMinor: v.LineTotalMinor,
		})
	}
	return buildOrder(o.ID, o.StoreID, o.Status, o.Currency, o.DeliveryStatus, o.TotalMinor, o.Revision, lines), nil
}

func (a api) ListCustomerOrders(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	rows, err := a.commerceQueries.ListCustomerOrders(r.Context(), subj)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.Order, 0, len(rows))
	for _, v := range rows {
		itemRows, err := a.commerceQueries.ListCustomerOrderItems(r.Context(), commercequeries.ListCustomerOrderItemsParams{ProviderSubject: subj, OrderID: v.ID})
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		lines := make([]httpapi.OrderLineItem, 0, len(itemRows))
		for _, li := range itemRows {
			lines = append(lines, httpapi.OrderLineItem{
				ItemId:         li.ItemID,
				Title:          li.Title,
				Unit:           li.Unit,
				UnitPriceMinor: li.UnitPriceMinor,
				Quantity:       li.Quantity,
				LineTotalMinor: li.LineTotalMinor,
			})
		}
		order := buildOrder(v.ID, v.StoreID, v.Status, v.Currency, v.DeliveryStatus, v.TotalMinor, v.Revision, lines)
		payment := httpapi.OrderPaymentStatus(v.PaymentStatus)
		order.PaymentStatus = &payment
		out = append(out, order)
	}
	httpapi.WriteJSON(w, 200, out)
}

// Compare the reserved snapshot before commit, including on idempotent replay.
func matchesOffers(input httpapi.CreateOrderInput, order httpapi.Order) bool {
	if input.Items[0].Expected == nil {
		return true
	}
	offers := make(map[int64]*httpapi.ExpectedOffer, len(input.Items))
	for _, item := range input.Items {
		offers[item.ItemId] = item.Expected
	}
	for _, line := range order.Items {
		e := offers[line.ItemId]
		if e == nil || e.Currency != order.Currency || e.PriceMinor != line.UnitPriceMinor || e.Title != line.Title || e.Unit != line.Unit {
			return false
		}
		delete(offers, line.ItemId)
	}
	return len(offers) == 0
}

func (a api) CreateOrder(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, itemIDs, quantities, ok := decodeCreateOrder(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	tx, err := a.db.Begin(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	defer tx.Rollback(r.Context())
	a.commerceQueries = a.commerceQueries.WithTx(tx)
	orderID, err := a.commerceQueries.CreateOrder(r.Context(), commercequeries.CreateOrderParams{
		Subject:     subj,
		TargetStore: input.StoreId,
		RequestKey:  pgtype.UUID{Bytes: input.RequestId, Valid: true},
		ItemIds:     itemIDs,
		Quantities:  quantities,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case orderID == -4:
		httpapi.WriteError(w, 403)
	case orderID == -2:
		httpapi.WriteError(w, 400)
	case orderID == 0:
		httpapi.WriteError(w, 404)
	case orderID < 0:
		httpapi.WriteError(w, 409)
	default:
		order, err := a.loadCustomerOrder(r.Context(), subj, orderID)
		if errors.Is(err, pgx.ErrNoRows) {
			httpapi.WriteError(w, 404)
			return
		}
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		if !matchesOffers(input, order) {
			httpapi.WriteError(w, 409)
			return
		}
		if err := tx.Commit(r.Context()); err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, order)
	}
}

func (a api) GetCustomerOrder(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	order, err := a.loadCustomerOrder(r.Context(), pgtype.UUID{Bytes: subject, Valid: true}, id)
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, order)
}

func (a api) CancelCustomerOrder(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	rev, ok := decodeOrderCancel(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	next, err := a.commerceQueries.CancelCustomerOrder(r.Context(), commercequeries.CancelCustomerOrderParams{
		Subject:     subj,
		TargetOrder: id,
		Expected:    rev,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == 0:
		httpapi.WriteError(w, 404)
	case next < 0:
		httpapi.WriteError(w, 409)
	default:
		order, err := a.loadCustomerOrder(r.Context(), subj, id)
		if errors.Is(err, pgx.ErrNoRows) {
			httpapi.WriteError(w, 404)
			return
		}
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, order)
	}
}

func (a api) ListStoreOrders(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	owned, err := a.merchantsQueries.IsStoreOwner(r.Context(), merchantsqueries.IsStoreOwnerParams{ProviderSubject: subj, StoreID: id})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if !owned {
		httpapi.WriteError(w, 404)
		return
	}
	rows, err := a.commerceQueries.ListStoreOrders(r.Context(), commercequeries.ListStoreOrdersParams{ProviderSubject: subj, StoreID: id})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.Order, 0, len(rows))
	for _, v := range rows {
		itemRows, err := a.commerceQueries.ListStoreOrderItems(r.Context(), commercequeries.ListStoreOrderItemsParams{ProviderSubject: subj, StoreID: id, OrderID: v.ID})
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		lines := make([]httpapi.OrderLineItem, 0, len(itemRows))
		for _, li := range itemRows {
			lines = append(lines, httpapi.OrderLineItem{
				ItemId:         li.ItemID,
				Title:          li.Title,
				Unit:           li.Unit,
				UnitPriceMinor: li.UnitPriceMinor,
				Quantity:       li.Quantity,
				LineTotalMinor: li.LineTotalMinor,
			})
		}
		out = append(out, buildOrder(v.ID, v.StoreID, v.Status, v.Currency, v.DeliveryStatus, v.TotalMinor, v.Revision, lines))
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a api) TransitionStoreOrder(w http.ResponseWriter, r *http.Request, id int64, orderId int64) {
	subject, ok := a.requireStoreOwner(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(orderId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	action, rev, ok := decodeOrderTransition(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	next, err := a.commerceQueries.TransitionStoreOrder(r.Context(), commercequeries.TransitionStoreOrderParams{
		Subject:     subj,
		TargetStore: id,
		TargetOrder: orderId,
		Expected:    rev,
		Action:      string(action),
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == 0:
		httpapi.WriteError(w, 404)
	case next < 0:
		httpapi.WriteError(w, 409)
	default:
		order, err := a.loadStoreOrder(r.Context(), subj, id, orderId)
		if errors.Is(err, pgx.ErrNoRows) {
			httpapi.WriteError(w, 404)
			return
		}
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, order)
	}
}
