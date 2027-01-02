package commerce

import (
	"encoding/json"
	"errors"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"net/http"
	"reflect"
)

func matchesStorePolicies(input *httpapi.StorePolicyRevisions, pages *[]httpapi.StorePage) bool {
	if pages == nil {
		return input == nil
	}
	actual := httpapi.StorePolicyRevisions{}
	for _, page := range *pages {
		switch page.Kind {
		case httpapi.Returns:
			actual.Returns = page.Revision
		case httpapi.Warranty:
			actual.Warranty = page.Revision
		case httpapi.Privacy:
			actual.Privacy = page.Revision
		case httpapi.Terms:
			actual.Terms = page.Revision
		default:
			return false
		}
	}
	if input == nil {
		return actual == (httpapi.StorePolicyRevisions{})
	}
	return *input == actual
}

func matchesOffers(input httpapi.CreateOrderInput, order httpapi.Order) bool {
	if !reflect.DeepEqual(input.OnTheWayRequest, order.OnTheWayRequest) || !reflect.DeepEqual(input.Gift, order.Gift) {
		return false
	}
	if !matchesStorePolicies(input.StorePolicyRevisions, order.StorePolicies) {
		return false
	}
	if input.StoreId != order.StoreId || input.ExpectedTotalMinor != order.TotalMinor {
		return false
	}
	if input.WalletMinor != nil && (order.PaymentSplit == nil || order.PaymentSplit.WalletMinor != *input.WalletMinor ||
		order.PaymentSplit.Currency != order.Currency || order.PaymentSplit.CashMinor != order.TotalMinor-*input.WalletMinor) ||
		input.WalletMinor == nil && order.PaymentSplit != nil {
		return false
	}

	if (input.HandoverMethod == nil) != (order.HandoverMethod == nil) ||
		(input.HandoverMethod != nil && *input.HandoverMethod != *order.HandoverMethod) {
		return false
	}
	if (input.PickupSelection == nil) != (order.PickupLocation == nil) ||
		input.PickupSelection != nil && (input.PickupSelection.BranchId != order.PickupLocation.BranchId || input.PickupSelection.Revision != order.PickupLocation.Revision) {
		return false
	}
	if !reflect.DeepEqual(input.CentralPickup, order.CentralPickup) {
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
		order.DeliveryDestination.RecipientName != input.DeliveryDestination.RecipientName ||
		!reflect.DeepEqual(order.DeliveryDestination.Latitude, input.DeliveryDestination.Latitude) ||
		!reflect.DeepEqual(order.DeliveryDestination.Longitude, input.DeliveryDestination.Longitude)) {
		return false
	}
	if review := input.AutomaticDiscountReview; review != nil {
		if review.DiscountMinor == 0 {
			if order.AppliedCoupon != nil {
				return false
			}
		} else if order.AppliedCoupon == nil || review.Code == nil ||
			order.AppliedCoupon.Code != *review.Code || order.AppliedCoupon.DiscountMinor != review.DiscountMinor {
			return false
		}
	} else if (input.CouponCode == nil) != (order.AppliedCoupon == nil) ||
		(input.CouponCode != nil && strings.ToUpper(strings.TrimSpace(*input.CouponCode)) != order.AppliedCoupon.Code) {
		return false
	}
	offers := make(map[int64]httpapi.OrderItemInput, len(input.Items))
	for _, item := range input.Items {
		offers[item.ItemId] = item
	}
	for _, line := range order.Items {
		item := offers[line.ItemId]
		if item.Quantity != line.Quantity {
			return false
		}
		e := item.Expected
		if e.Currency != order.Currency || e.PriceMinor != line.UnitPriceMinor || e.Title != line.Title || e.Unit != line.Unit {
			return false
		}
		if e.CatalogIdentityVersion != nil && (line.CatalogIdentityVersion == nil || *e.CatalogIdentityVersion != *line.CatalogIdentityVersion) {
			return false
		}
		if !reflect.DeepEqual(item.MeasuredQuantity, line.MeasuredQuantity) {
			return false
		}
		if (item.PreparationNote == nil) != (line.PreparationNote == nil) ||
			item.PreparationNote != nil && item.PreparationNote.Text != *line.PreparationNote {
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
	input, itemIDs, quantities, ok := decodeReviewedCheckout(r)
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
	var draftBinding commercequeries.BindReviewedDraftParams
	if input.DraftToken != nil {
		draftBinding = commercequeries.BindReviewedDraftParams{
			Subject: subj, Token: pgtype.UUID{Bytes: *input.DraftToken, Valid: true},
			RequestKey: pgtype.UUID{Bytes: input.RequestId, Valid: true}, Reviewed: reviewed,
		}
		result, err := a.queries.BindReviewedDraft(r.Context(), draftBinding)
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		if result != 1 {
			httpapi.WriteError(w, 409)
			return
		}
	}
	var handoverMethod, deliveryAddress, recipientName, deliverySource pgtype.Text
	var serviceAreaID pgtype.Int8
	var latitude, longitude pgtype.Float8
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
		if input.DeliveryDestination.Latitude != nil && input.DeliveryDestination.Longitude != nil {
			latitude = pgtype.Float8{Float64: *input.DeliveryDestination.Latitude, Valid: true}
			longitude = pgtype.Float8{Float64: *input.DeliveryDestination.Longitude, Valid: true}
		}
	}
	var branch pgtype.UUID
	var pickupRevision pgtype.Int8
	if input.PickupSelection != nil {
		branch = pgtype.UUID{Bytes: input.PickupSelection.BranchId, Valid: true}
		parsed, _ := strconv.ParseInt(input.PickupSelection.Revision, 10, 64)
		pickupRevision = pgtype.Int8{Int64: parsed, Valid: true}
	}
	var couponCode pgtype.Text
	if input.CouponCode != nil {
		couponCode = pgtype.Text{String: strings.ToUpper(strings.TrimSpace(*input.CouponCode)), Valid: true}
	}
	if input.AutomaticDiscountReview != nil && input.AutomaticDiscountReview.Code != nil {
		couponCode = pgtype.Text{String: *input.AutomaticDiscountReview.Code, Valid: true}
	}
	tender := "wallet"
	if input.PaymentMode != nil {
		tender = string(*input.PaymentMode)
	}
	var savedAddressID pgtype.Int8
	if input.SavedAddressId != nil {
		savedAddressID = pgtype.Int8{Int64: *input.SavedAddressId, Valid: true}
	}
	var orderID int64
	if m := input.Items[0].MeasuredQuantity; m != nil {
		revision, _ := strconv.ParseInt(m.OfferRevision, 10, 64)
		var central []byte
		if input.CentralPickup != nil {
			central, err = json.Marshal(input.CentralPickup)
			if err != nil {
				httpapi.WriteError(w, 400)
				return
			}
		}
		orderID, err = a.queries.CreateMeasuredPickupOrder(r.Context(), commercequeries.CreateMeasuredPickupOrderParams{
			Subject: subj, TargetStore: input.StoreId, RequestKey: pgtype.UUID{Bytes: input.RequestId, Valid: true},
			TargetItem: input.Items[0].ItemId, Kind: string(m.Kind), RequestedBase: m.RequestedBase,
			ExpectedRevision: revision, ExpectedRate: m.RateMinor, ExpectedCurrency: m.Currency,
			PickupBranch: branch, PickupRevision: pickupRevision, CentralPickup: central,
		})
	} else if input.WalletMinor != nil {
		orderID, err = a.queries.CreateMixedOrder(r.Context(), commercequeries.CreateMixedOrderParams{
			Subject: subj, TargetStore: input.StoreId, RequestKey: pgtype.UUID{Bytes: input.RequestId, Valid: true},
			ItemIds: itemIDs, Quantities: quantities, HandoverMethod: handoverMethod, ServiceAreaID: serviceAreaID,
			DeliveryAddress: deliveryAddress, RecipientName: recipientName, DeliverySource: deliverySource,
			PickupBranch: branch, PickupRevision: pickupRevision, CouponCode: couponCode,
			RiskConfirmed: input.RiskConfirmed != nil && *input.RiskConfirmed, Latitude: latitude,
			Longitude: longitude, SavedAddressID: savedAddressID, WalletMinor: *input.WalletMinor,
		})
	} else {
		orderID, err = a.queries.CreateOrder(r.Context(), commercequeries.CreateOrderParams{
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
			PickupBranch:    branch, PickupRevision: pickupRevision,
			CouponCode:    couponCode,
			Tender:        tender,
			RiskConfirmed: input.RiskConfirmed != nil && *input.RiskConfirmed,
			Latitude:      latitude, Longitude: longitude, SavedAddressID: savedAddressID,
		})
	}
	pgCode, isPG := httpapi.PGErrorCode(err)
	switch {
	case isPG && pgCode == "22023":
		httpapi.WriteError(w, 400)
	case isPG && pgCode == "40001":
		httpapi.WriteError(w, 409)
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
		bound, err := a.queries.BindOrderPreparationNotes(r.Context(), commercequeries.BindOrderPreparationNotesParams{
			Subject: subj, TargetOrder: orderID, RequestKey: pgtype.UUID{Bytes: input.RequestId, Valid: true}, Reviewed: reviewed,
		})
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		if bound != 1 {
			status := 409
			if bound == -4 {
				status = 403
			} else if bound == -2 {
				status = 400
			}
			httpapi.WriteError(w, status)
			return
		}
		giftBound, giftErr := a.queries.BindOrderGift(r.Context(), commercequeries.BindOrderGiftParams{
			Subject: subj, TargetOrder: orderID, RequestKey: pgtype.UUID{Bytes: input.RequestId, Valid: true}, Reviewed: reviewed,
		})
		if giftErr != nil {
			httpapi.WriteError(w, 503)
			return
		}
		if giftBound != 1 {
			status := 409
			if giftBound == -4 {
				status = 403
			} else if giftBound == -2 {
				status = 400
			}
			httpapi.WriteError(w, status)
			return
		}
		onWayBound, onWayErr := a.queries.BindOrderOnWayRequest(r.Context(), commercequeries.BindOrderOnWayRequestParams{
			Subject: subj, TargetOrder: orderID, RequestKey: pgtype.UUID{Bytes: input.RequestId, Valid: true}, Reviewed: reviewed,
		})
		if onWayErr != nil {
			httpapi.WriteError(w, 503)
			return
		}
		if onWayBound != 1 {
			status := 409
			if onWayBound == -4 {
				status = 403
			} else if onWayBound == -2 {
				status = 400
			}
			httpapi.WriteError(w, status)
			return
		}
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
		if input.DraftToken != nil {
			draftBinding.TargetOrder = pgtype.Int8{Int64: orderID, Valid: true}
			result, err := a.queries.BindReviewedDraft(r.Context(), draftBinding)
			if err != nil {
				httpapi.WriteError(w, 503)
				return
			}
			if result != 1 {
				httpapi.WriteError(w, 409)
				return
			}
		}
		if err := tx.Commit(r.Context()); err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, order)
	}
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
	code, isPG := httpapi.PGErrorCode(err)
	safetyConflict := isPG && (code == "BS002" || code == "40001")
	switch {
	case safetyConflict:
		httpapi.WriteError(w, 409)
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
