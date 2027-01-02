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

func (a Commerce) readCustomerOrders(ctx context.Context, subj pgtype.UUID, orderID pgtype.Int8, includeReview, includeReturns bool) ([]httpapi.Order, error) {
	return a.readCustomerOrderRows(ctx, commercequeries.ReadCustomerOrdersParams{
		ProviderSubject: subj, OrderID: orderID, IncludeReview: includeReview, IncludeReturns: includeReturns,
	})
}

func (a Commerce) readCustomerOrderRows(ctx context.Context, params commercequeries.ReadCustomerOrdersParams) ([]httpapi.Order, error) {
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
		if row.OnTheWayRequest != "" {
			if !httpapi.ValidTextField(row.OnTheWayRequest, 300) {
				return nil, errors.New("invalid on-way request")
			}
			order.OnTheWayRequest = &row.OnTheWayRequest
		}
		if row.Gift != nil {
			var gift httpapi.OrderGift
			if err := json.Unmarshal(row.Gift, &gift); err != nil ||
				gift.Message != nil && (*gift.Message == "" || !httpapi.ValidTextField(*gift.Message, 300)) {
				return nil, errors.New("invalid order gift")
			}
			order.Gift = &gift
			order.GiftReceiptAvailable = &row.GiftReceiptAvailable
		}
		if row.DeliveryReschedulePending {
			pending := true
			order.DeliveryReschedulePending = &pending
		}
		if row.ItemRemovalPending {
			pending := true
			order.ItemRemovalPending = &pending
		}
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
		if row.StorePolicies != nil {
			var policies []httpapi.StorePage
			if err := json.Unmarshal(row.StorePolicies, &policies); err != nil || policies == nil || len(policies) > 4 {
				return nil, errors.New("invalid store policy snapshot")
			}
			seen := make(map[httpapi.StorePageKind]bool)
			for _, page := range policies {
				if page.StoreId != order.StoreId || page.Status != httpapi.StorePageStatusPublished ||
					!page.Kind.Valid() || (page.Kind != httpapi.Returns && page.Kind != httpapi.Warranty &&
					page.Kind != httpapi.Privacy && page.Kind != httpapi.Terms) ||
					seen[page.Kind] || !httpapi.ValidSafeID(page.Revision) || page.EffectiveAt.IsZero() {
					return nil, errors.New("invalid store policy snapshot")
				}
				seen[page.Kind] = true
			}
			order.StorePolicies = &policies
		}
		payment := httpapi.OrderPaymentStatus(row.PaymentStatus)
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
			address:       pgtype.Text{String: row.DeliveryAddress, Valid: row.DeliveryAddress != ""},
			recipientName: pgtype.Text{String: row.RecipientName, Valid: row.RecipientName != ""},
		})
		if row.Status == "pending" {
			order.AcceptanceReady = &row.AcceptanceReady
		}
		if row.ItemRemovalPending {
			pending := true
			order.ItemRemovalPending = &pending
		}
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

func (a Commerce) loadCustomerOrder(ctx context.Context, subj pgtype.UUID, id int64) (httpapi.Order, error) {
	return oneOrder(a.readCustomerOrders(ctx, subj, pgtype.Int8{Int64: id, Valid: true}, false, false))
}

func (a Commerce) loadStoreOrder(ctx context.Context, subj pgtype.UUID, storeID, orderID int64) (httpapi.Order, error) {
	return oneOrder(a.readStoreOrders(ctx, subj, storeID, pgtype.Int8{Int64: orderID, Valid: true}, false, false))
}

func (a Commerce) ListCustomerOrders(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	out, err := a.readCustomerOrders(r.Context(), pgtype.UUID{Bytes: subject, Valid: true}, pgtype.Int8{}, false, false)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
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
		pgtype.Int8{Int64: id, Valid: true}, reviewRequested(params.IncludeAfterDeliveryReview, params.IncludeReturnInspection), boolRequested(params.IncludeReturnInspection)))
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
	owned, err := a.queries.CanReadStoreOrders(r.Context(), commercequeries.CanReadStoreOrdersParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id,
	})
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
	httpapi.WriteJSON(w, 200, out)
}
