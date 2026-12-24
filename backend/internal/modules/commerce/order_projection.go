package commerce

import (
	"errors"
	"strconv"

	"encoding/json"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type orderHandover struct {
	method              pgtype.Text
	source              pgtype.Text
	serviceAreaID       pgtype.Int8
	cityName            pgtype.Text
	serviceAreaName     pgtype.Text
	address             pgtype.Text
	recipientName       pgtype.Text
	latitude, longitude pgtype.Float8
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
			if handover.latitude.Valid && handover.longitude.Valid {
				order.DeliveryDestination.Latitude = &handover.latitude.Float64
				order.DeliveryDestination.Longitude = &handover.longitude.Float64
			}
		}
	}
	return order
}

func attachPickup(order *httpapi.Order, raw []byte) error {
	if len(raw) == 0 || string(raw) == "null" {
		return nil
	}
	var fields map[string]any
	if json.Unmarshal(raw, &fields) != nil || order.HandoverMethod == nil ||
		*order.HandoverMethod != httpapi.HandoverMethodPickup {
		return errors.New("invalid pickup snapshot")
	}
	if _, branch := fields["branchId"]; !branch {
		central, valid := parseCentralPickup(fields)
		if !valid {
			return errors.New("invalid central pickup snapshot")
		}
		order.CentralPickup = &central
		return nil
	}
	var snap httpapi.PickupLocation
	if json.Unmarshal(raw, &snap) != nil || snap.BranchId == uuid.Nil || snap.Address == "" || snap.Name == "" ||
		order.HandoverMethod == nil || *order.HandoverMethod != httpapi.HandoverMethodPickup {
		return errors.New("invalid pickup snapshot")
	}
	order.PickupLocation = &snap
	return nil
}

func attachAfterDeliveryReview(order *httpapi.Order, raw []byte) error {
	if len(raw) == 0 || string(raw) == "null" {
		return nil
	}
	review, ok := decodeAfterDeliveryProjection(raw, order.Id)
	if !ok || order.Status != httpapi.OrderStatusCompleted {
		return errors.New("invalid after-delivery review")
	}
	order.AfterDeliveryReview = &review
	return nil
}

func attachAppliedCoupon(order *httpapi.Order, raw []byte) error {
	if len(raw) == 0 || string(raw) == "null" {
		return nil
	}
	var snap httpapi.AppliedOrderCoupon
	if json.Unmarshal(raw, &snap) != nil || snap.Code == "" || snap.DiscountMinor < 0 || snap.FinalTotalMinor != order.TotalMinor {
		return errors.New("invalid applied coupon snapshot")
	}
	order.AppliedCoupon = &snap
	return nil
}

// The projections return order headers and lines in one PostgreSQL statement,
// so a read cannot mix snapshots or make one database trip per order.
