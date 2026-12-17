package commerce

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
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeCreateOrder(body io.Reader) (httpapi.CreateOrderInput, []int64, []int32, bool) {
	var out httpapi.CreateOrderInput
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(body, 65536,
		[]string{"requestId", "storeId", "items"},
		[]string{"handoverMethod", "deliveryDestination", "deliverySource"})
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

	if handoverRaw, hasHandover := fields["handoverMethod"]; hasHandover {
		methodStr, okM := handoverRaw.(string)
		method := httpapi.HandoverMethod(methodStr)
		if !okM || !method.Valid() {
			return out, nil, nil, false
		}
		out.HandoverMethod = &method
	}
	if destRaw, hasDest := fields["deliveryDestination"]; hasDest {
		if out.HandoverMethod == nil || *out.HandoverMethod != httpapi.HandoverMethodDelivery {
			return out, nil, nil, false
		}
		destObj, okD := destRaw.(map[string]any)
		if !okD || len(destObj) != 3 {
			return out, nil, nil, false
		}
		areaID, okArea := httpapi.ParseStrictInt64(destObj["serviceAreaId"], 1, 9007199254740991)
		address, okAddr := destObj["address"].(string)
		recipient, okRec := destObj["recipientName"].(string)
		if !okArea || !okAddr || !okRec ||
			address == "" || !httpapi.ValidTextField(address, 240) ||
			recipient == "" || !httpapi.ValidTextField(recipient, 100) {
			return out, nil, nil, false
		}
		out.DeliveryDestination = &httpapi.DeliveryDestinationInput{
			ServiceAreaId: areaID,
			Address:       address,
			RecipientName: recipient,
		}
	}
	if sourceRaw, hasSource := fields["deliverySource"]; hasSource {
		sourceStr, ok := sourceRaw.(string)
		source := httpapi.DeliverySource(sourceStr)
		if !ok || !source.Valid() || out.HandoverMethod == nil || *out.HandoverMethod != httpapi.HandoverMethodDelivery {
			return out, nil, nil, false
		}
		out.DeliverySource = &source
	}
	if out.HandoverMethod != nil && *out.HandoverMethod == httpapi.HandoverMethodDelivery && out.DeliveryDestination == nil {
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
			price, ok := httpapi.ParseStrictInt64(e["priceMinor"], 0, 9007199254740991)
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
		RequestId:           reqID,
		StoreId:             storeID,
		Items:               items,
		HandoverMethod:      out.HandoverMethod,
		DeliverySource:      out.DeliverySource,
		DeliveryDestination: out.DeliveryDestination,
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

type orderHandover struct {
	method          pgtype.Text
	source          pgtype.Text
	serviceAreaID   pgtype.Int8
	cityName        pgtype.Text
	serviceAreaName pgtype.Text
	address         pgtype.Text
	recipientName   pgtype.Text
}

func buildOrder(id, storeID int64, status, currency, delivery string, totalMinor, revision int64, lines []httpapi.OrderLineItem, handover orderHandover) httpapi.Order {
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
	if handover.method.Valid {
		method := httpapi.HandoverMethod(handover.method.String)
		order.HandoverMethod = &method
		if method == httpapi.HandoverMethodDelivery && handover.source.Valid {
			source := httpapi.DeliverySource(handover.source.String)
			order.DeliverySource = &source
		}
		if method == httpapi.HandoverMethodDelivery && handover.serviceAreaID.Valid &&
			handover.cityName.Valid && handover.serviceAreaName.Valid &&
			handover.address.Valid && handover.recipientName.Valid {
			order.DeliveryDestination = &httpapi.OrderDeliveryDestination{
				ServiceAreaId:   handover.serviceAreaID.Int64,
				CityName:        handover.cityName.String,
				ServiceAreaName: handover.serviceAreaName.String,
				Address:         handover.address.String,
				RecipientName:   handover.recipientName.String,
			}
		}
	}
	return order
}

func (a Commerce) loadCustomerOrder(ctx context.Context, subj pgtype.UUID, id int64) (httpapi.Order, error) {
	o, err := a.queries.GetCustomerOrder(ctx, commercequeries.GetCustomerOrderParams{ProviderSubject: subj, ID: id})
	if err != nil {
		return httpapi.Order{}, err
	}
	rows, err := a.queries.ListCustomerOrderItems(ctx, commercequeries.ListCustomerOrderItemsParams{ProviderSubject: subj, OrderID: id})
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
	order := buildOrder(o.ID, o.StoreID, o.Status, o.Currency, o.DeliveryStatus, o.TotalMinor, o.Revision, lines, orderHandover{
		method: o.HandoverMethod, source: o.DeliverySource, serviceAreaID: o.DeliveryServiceAreaID,
		cityName: o.DeliveryCityName, serviceAreaName: o.DeliveryServiceAreaName,
		address: o.DeliveryAddress, recipientName: o.RecipientName,
	})
	payment := httpapi.OrderPaymentStatus(o.PaymentStatus)
	order.PaymentStatus = &payment
	return order, nil
}

func (a Commerce) loadStoreOrder(ctx context.Context, subj pgtype.UUID, storeID, orderID int64) (httpapi.Order, error) {
	o, err := a.queries.GetStoreOrder(ctx, commercequeries.GetStoreOrderParams{ProviderSubject: subj, StoreID: storeID, ID: orderID})
	if err != nil {
		return httpapi.Order{}, err
	}
	rows, err := a.queries.ListStoreOrderItems(ctx, commercequeries.ListStoreOrderItemsParams{ProviderSubject: subj, StoreID: storeID, OrderID: orderID})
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
	return buildOrder(o.ID, o.StoreID, o.Status, o.Currency, o.DeliveryStatus, o.TotalMinor, o.Revision, lines, orderHandover{
		method: o.HandoverMethod, source: o.DeliverySource, serviceAreaID: o.DeliveryServiceAreaID,
		cityName: o.DeliveryCityName, serviceAreaName: o.DeliveryServiceAreaName,
		address: o.DeliveryAddress, recipientName: o.RecipientName,
	}), nil
}

func (a Commerce) ListCustomerOrders(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	rows, err := a.queries.ListCustomerOrders(r.Context(), subj)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.Order, 0, len(rows))
	for _, v := range rows {
		itemRows, err := a.queries.ListCustomerOrderItems(r.Context(), commercequeries.ListCustomerOrderItemsParams{ProviderSubject: subj, OrderID: v.ID})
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
		order := buildOrder(v.ID, v.StoreID, v.Status, v.Currency, v.DeliveryStatus, v.TotalMinor, v.Revision, lines, orderHandover{
			method: v.HandoverMethod, source: v.DeliverySource, serviceAreaID: v.DeliveryServiceAreaID,
			cityName: v.DeliveryCityName, serviceAreaName: v.DeliveryServiceAreaName,
			address: v.DeliveryAddress, recipientName: v.RecipientName,
		})
		payment := httpapi.OrderPaymentStatus(v.PaymentStatus)
		order.PaymentStatus = &payment
		out = append(out, order)
	}
	httpapi.WriteJSON(w, 200, out)
}

// Compare the reserved snapshot before commit, including on idempotent replay.
func matchesOffers(input httpapi.CreateOrderInput, order httpapi.Order) bool {
	if (input.HandoverMethod == nil) != (order.HandoverMethod == nil) ||
		(input.HandoverMethod != nil && *input.HandoverMethod != *order.HandoverMethod) {
		return false
	}
	inputSource := input.DeliverySource
	if inputSource == nil && input.HandoverMethod != nil && *input.HandoverMethod == httpapi.HandoverMethodDelivery {
		legacyStoreSource := httpapi.DeliverySourceStore
		inputSource = &legacyStoreSource
	}
	if (inputSource == nil) != (order.DeliverySource == nil) ||
		(inputSource != nil && *inputSource != *order.DeliverySource) {
		return false
	}
	if (input.DeliveryDestination == nil) != (order.DeliveryDestination == nil) {
		return false
	}
	if input.DeliveryDestination != nil && (order.DeliveryDestination.ServiceAreaId != input.DeliveryDestination.ServiceAreaId ||
		order.DeliveryDestination.Address != input.DeliveryDestination.Address ||
		order.DeliveryDestination.RecipientName != input.DeliveryDestination.RecipientName) {
		return false
	}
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

func (a Commerce) CreateOrder(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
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
	a.queries = a.queries.WithTx(tx)
	reviewed, err := checkoutBody(input)
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	guard, err := a.queries.GuardCheckoutAttempt(r.Context(), commercequeries.GuardCheckoutAttemptParams{
		Subject: subj, RequestKey: pgtype.UUID{Bytes: input.RequestId, Valid: true}, Reviewed: reviewed,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if guard == -4 {
		httpapi.WriteError(w, 403)
		return
	}
	if guard != 1 {
		httpapi.WriteError(w, 409)
		return
	}
	var handoverMethod, deliveryAddress, recipientName, deliverySource pgtype.Text
	var serviceAreaID pgtype.Int8
	if input.HandoverMethod != nil {
		handoverMethod = pgtype.Text{String: string(*input.HandoverMethod), Valid: true}
	}
	if input.DeliverySource != nil {
		deliverySource = pgtype.Text{String: string(*input.DeliverySource), Valid: true}
	} else if input.HandoverMethod != nil && *input.HandoverMethod == httpapi.HandoverMethodDelivery {
		deliverySource = pgtype.Text{String: string(httpapi.DeliverySourceStore), Valid: true}
	}
	if input.DeliveryDestination != nil {
		serviceAreaID = pgtype.Int8{Int64: input.DeliveryDestination.ServiceAreaId, Valid: true}
		deliveryAddress = pgtype.Text{String: input.DeliveryDestination.Address, Valid: true}
		recipientName = pgtype.Text{String: input.DeliveryDestination.RecipientName, Valid: true}
	}
	orderID, err := a.queries.CreateOrder(r.Context(), commercequeries.CreateOrderParams{
		Subject:         subj,
		TargetStore:     input.StoreId,
		RequestKey:      pgtype.UUID{Bytes: input.RequestId, Valid: true},
		ItemIds:         itemIDs,
		Quantities:      quantities,
		HandoverMethod:  handoverMethod,
		ServiceAreaID:   serviceAreaID,
		DeliveryAddress: deliveryAddress,
		RecipientName:   recipientName,
		DeliverySource:  deliverySource,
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

func (a Commerce) GetCustomerOrder(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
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

// GetCustomerOrderRequest is a read-only reconciliation of a prior checkout.
func (a Commerce) GetCustomerOrderRequest(w http.ResponseWriter, r *http.Request, requestId uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if requestId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	id, err := a.queries.GetCustomerOrderRequestID(r.Context(), commercequeries.GetCustomerOrderRequestIDParams{
		Subject: subj, RequestKey: pgtype.UUID{Bytes: requestId, Valid: true},
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if id == 0 {
		httpapi.WriteError(w, 404)
		return
	}
	order, err := a.loadCustomerOrder(r.Context(), subj, id)
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, httpapi.CheckoutReceipt{RequestId: requestId, Order: order})
}

func (a Commerce) CancelCustomerOrder(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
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
	next, err := a.queries.CancelCustomerOrder(r.Context(), commercequeries.CancelCustomerOrderParams{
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

func (a Commerce) ListStoreOrders(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	subj := pgtype.UUID{Bytes: subject, Valid: true}
	owned, err := a.ownsStore(r.Context(), subject, id)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if !owned {
		httpapi.WriteError(w, 404)
		return
	}
	rows, err := a.queries.ListStoreOrders(r.Context(), commercequeries.ListStoreOrdersParams{ProviderSubject: subj, StoreID: id})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.Order, 0, len(rows))
	for _, v := range rows {
		itemRows, err := a.queries.ListStoreOrderItems(r.Context(), commercequeries.ListStoreOrderItemsParams{ProviderSubject: subj, StoreID: id, OrderID: v.ID})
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
		out = append(out, buildOrder(v.ID, v.StoreID, v.Status, v.Currency, v.DeliveryStatus, v.TotalMinor, v.Revision, lines, orderHandover{
			method: v.HandoverMethod, source: v.DeliverySource, serviceAreaID: v.DeliveryServiceAreaID,
			cityName: v.DeliveryCityName, serviceAreaName: v.DeliveryServiceAreaName,
			address: v.DeliveryAddress, recipientName: v.RecipientName,
		}))
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Commerce) TransitionStoreOrder(w http.ResponseWriter, r *http.Request, id int64, orderId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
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
	next, err := a.queries.TransitionStoreOrder(r.Context(), commercequeries.TransitionStoreOrderParams{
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
