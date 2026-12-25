package commerce

import (
	"context"
	"errors"

	"encoding/json"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"net/http"
)

// Strict clients opt in to the representations they understand.
type paymentCapabilities struct {
	custody bool
	cashDue bool
}

func customerPaymentCapabilities(r *http.Request) paymentCapabilities {
	values := r.Header.Values("X-BTHWANI-Order-Payment")
	if len(values) != 1 {
		return paymentCapabilities{}
	}
	switch values[0] {
	case "cash-custody-v1":
		return paymentCapabilities{custody: true}
	case "cash-coverage-v1":
		return paymentCapabilities{custody: true, cashDue: true}
	default:
		return paymentCapabilities{}
	}
}

func customerPaymentStatus(status string, capabilities paymentCapabilities) httpapi.OrderPaymentStatus {
	if (!capabilities.custody && (status == "cash_collected" || status == "cash_handed_over")) ||
		(!capabilities.cashDue && status == "cash_due") {
		return httpapi.OrderPaymentStatusUnpaid
	}
	return httpapi.OrderPaymentStatus(status)
}

func writeCustomerOrderJSON(w http.ResponseWriter, value any, requests ...*http.Request) {
	w.Header().Add("Vary", "X-BTHWANI-Order-Payment")
	writePackOrderJSON(w, value, requests...)
}

func (a Commerce) readCustomerOrders(ctx context.Context, subj pgtype.UUID, orderID pgtype.Int8, includeReview, includeReturns bool, capabilities paymentCapabilities) ([]httpapi.Order, error) {
	return a.readCustomerOrderRows(ctx, commercequeries.ReadCustomerOrdersParams{
		ProviderSubject: subj, OrderID: orderID, IncludeReview: includeReview, IncludeReturns: includeReturns,
	}, capabilities)
}

func (a Commerce) readCustomerOrderRows(ctx context.Context, params commercequeries.ReadCustomerOrdersParams, capabilities paymentCapabilities) ([]httpapi.Order, error) {
	rows, err := a.queries.ReadCustomerOrders(ctx, params)
	if err != nil {
		return nil, err
	}
	out := make([]httpapi.Order, 0, len(rows))
	for _, row := range rows {
		var lines []httpapi.OrderLineItem
		if err := json.Unmarshal(row.Items, &lines); err != nil {
			return nil, err
		}
		order := buildOrder(row.ID, row.StoreID, row.Status, row.Currency, row.DeliveryStatus, row.TotalMinor, row.Revision, lines, orderHandover{
			method: row.HandoverMethod, source: row.DeliverySource, serviceAreaID: row.DeliveryServiceAreaID,
			cityName: row.DeliveryCityName, serviceAreaName: row.DeliveryServiceAreaName,
			address: row.DeliveryAddress, recipientName: row.RecipientName,
			latitude: row.DeliveryLatitude, longitude: row.DeliveryLongitude,
		})
		order.AssignedVehicle, err = httpapi.DecodeAssignedVehicle(row.AssignedVehicle)
		if err != nil {
			return nil, err
		}
		if err := attachPickup(&order, row.PickupLocation); err != nil {
			return nil, err
		}
		if err := attachAfterDeliveryReview(&order, row.AfterDeliveryReview); err != nil {
			return nil, err
		}
		if err := attachReturnInspections(&order, row.ReturnedItems); err != nil {
			return nil, err
		}
		if err := attachPaymentSplit(&order, row.PaymentSplit); err != nil {
			return nil, err
		}
		if err := attachAppliedCoupon(&order, row.AppliedCoupon); err != nil {
			return nil, err
		}
		payment := customerPaymentStatus(row.PaymentStatus, capabilities)
		order.PaymentStatus = &payment
		out = append(out, order)
	}
	return out, nil
}

func (a Commerce) readStoreOrders(ctx context.Context, subj pgtype.UUID, storeID int64, orderID pgtype.Int8, includeReview, includeReturns bool) ([]httpapi.Order, error) {
	return a.readStoreOrderRows(ctx, commercequeries.ReadStoreOrdersParams{
		ProviderSubject: subj, StoreID: storeID, OrderID: orderID, IncludeReview: includeReview, IncludeReturns: includeReturns,
	})
}

func (a Commerce) readStoreOrderRows(ctx context.Context, params commercequeries.ReadStoreOrdersParams) ([]httpapi.Order, error) {
	rows, err := a.queries.ReadStoreOrders(ctx, params)
	if err != nil {
		return nil, err
	}
	out := make([]httpapi.Order, 0, len(rows))
	for _, row := range rows {
		var lines []httpapi.OrderLineItem
		if err := json.Unmarshal(row.Items, &lines); err != nil {
			return nil, err
		}
		order := buildOrder(row.ID, row.StoreID, row.Status, row.Currency, row.DeliveryStatus, row.TotalMinor, row.Revision, lines, orderHandover{
			method: row.HandoverMethod, source: row.DeliverySource, serviceAreaID: row.DeliveryServiceAreaID,
			cityName: row.DeliveryCityName, serviceAreaName: row.DeliveryServiceAreaName,
			address: row.DeliveryAddress, recipientName: row.RecipientName,
		})
		order.AssignedVehicle, err = httpapi.DecodeAssignedVehicle(row.AssignedVehicle)
		if err != nil {
			return nil, err
		}
		if err := attachPickup(&order, row.PickupLocation); err != nil {
			return nil, err
		}
		if err := attachAfterDeliveryReview(&order, row.AfterDeliveryReview); err != nil {
			return nil, err
		}
		if err := attachReturnInspections(&order, row.ReturnedItems); err != nil {
			return nil, err
		}
		if err := attachPaymentSplit(&order, row.PaymentSplit); err != nil {
			return nil, err
		}
		if err := attachAppliedCoupon(&order, row.AppliedCoupon); err != nil {
			return nil, err
		}
		out = append(out, order)
	}
	return out, nil
}

func oneOrder(rows []httpapi.Order, err error) (httpapi.Order, error) {
	if err != nil {
		return httpapi.Order{}, err
	}
	if len(rows) == 0 {
		return httpapi.Order{}, pgx.ErrNoRows
	}
	if len(rows) != 1 {
		return httpapi.Order{}, errors.New("ambiguous order projection")
	}
	return rows[0], nil
}

func (a Commerce) loadCustomerOrder(ctx context.Context, subj pgtype.UUID, id int64, capabilities paymentCapabilities) (httpapi.Order, error) {
	return oneOrder(a.readCustomerOrders(ctx, subj, pgtype.Int8{Int64: id, Valid: true}, false, false, capabilities))
}

func (a Commerce) loadStoreOrder(ctx context.Context, subj pgtype.UUID, storeID, orderID int64) (httpapi.Order, error) {
	return oneOrder(a.readStoreOrders(ctx, subj, storeID, pgtype.Int8{Int64: orderID, Valid: true}, false, false))
}

func (a Commerce) ListCustomerOrders(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	out, err := a.readCustomerOrders(r.Context(), pgtype.UUID{Bytes: subject, Valid: true}, pgtype.Int8{}, false, false, customerPaymentCapabilities(r))
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	writeCustomerOrderJSON(w, out, r)
}

// Compare the reserved snapshot before commit, including on idempotent replay.

func (a Commerce) GetCustomerOrder(w http.ResponseWriter, r *http.Request, id int64, params httpapi.GetCustomerOrderParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	if len(r.URL.Query()["includeAfterDeliveryReview"]) > 1 || len(r.URL.Query()["includeReturnInspection"]) > 1 {
		httpapi.WriteError(w, 400)
		return
	}
	order, err := oneOrder(a.readCustomerOrders(r.Context(), pgtype.UUID{Bytes: subject, Valid: true},
		pgtype.Int8{Int64: id, Valid: true}, reviewRequested(params.IncludeAfterDeliveryReview, params.IncludeReturnInspection), boolRequested(params.IncludeReturnInspection), customerPaymentCapabilities(r)))
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	writeCustomerOrderJSON(w, order, r)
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
	order, err := a.loadCustomerOrder(r.Context(), subj, id, customerPaymentCapabilities(r))
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	writeCustomerOrderJSON(w, httpapi.CheckoutReceipt{RequestId: requestId, Order: order}, r)
}

func (a Commerce) ListStoreOrders(w http.ResponseWriter, r *http.Request, id int64, params httpapi.ListStoreOrdersParams) {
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
	if len(r.URL.Query()["includeAfterDeliveryReview"]) > 1 || len(r.URL.Query()["includeReturnInspection"]) > 1 {
		httpapi.WriteError(w, 400)
		return
	}
	out, err := a.readStoreOrders(r.Context(), subj, id, pgtype.Int8{}, reviewRequested(params.IncludeAfterDeliveryReview, params.IncludeReturnInspection), boolRequested(params.IncludeReturnInspection))
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	writePackOrderJSON(w, out, r)
}
