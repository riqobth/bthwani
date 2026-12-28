package delivery

import (
	"crypto/rand"
	"math/big"
	"net/http"
	"slices"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const (
	wheelMaxPrizeUnits = int32(300)
	wheelRollSpace     = int64(10000)
)

func drawSyntheticWheelPrize(roll int64) int32 {
	switch {
	case roll < 7000:
		return 0
	case roll < 9500:
		return 100
	default:
		return wheelMaxPrizeUnits
	}
}

func (s *Study) PreviewDeliveryStudyOrderFee(w http.ResponseWriter, r *http.Request) {
	person, ok := s.identity.RequirePersonID(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStrictObjectFieldsWithOptional(
		r.Body,
		4096,
		[]string{"storeId", "subtotalMinor", "baseDeliveryFeeMinor"},
		[]string{"orderId", "consume"},
	)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	storeID, _ := f["storeId"].(string)
	subtotal, subOK := httpapi.ParseStrictInt32(f["subtotalMinor"], 0, 1000000)
	baseFee, feeOK := httpapi.ParseStrictInt32(f["baseDeliveryFeeMinor"], 0, 100000)
	if !studyKey.MatchString(storeID) || !subOK || !feeOK {
		httpapi.WriteError(w, 400)
		return
	}
	orderID := "preview-order"
	if rawOrder, exists := f["orderId"]; exists && rawOrder != nil {
		str, isStr := rawOrder.(string)
		if !isStr || !studyKey.MatchString(str) {
			httpapi.WriteError(w, 400)
			return
		}
		orderID = str
	}
	consume := false
	if rawConsume, exists := f["consume"]; exists && rawConsume != nil {
		b, isBool := rawConsume.(bool)
		if !isBool {
			httpapi.WriteError(w, 400)
			return
		}
		consume = b
	}

	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.now()
	sub, exists := s.subscriptions[person]
	if !exists || !now.Before(sub.ends) {
		reason := "لا يوجد اشتراك توصيل تجريبي نشط."
		httpapi.WriteJSON(w, 200, httpapi.DeliveryStudyOrderFeeResult{
			Covered:                     false,
			OriginalFeeMinor:            baseFee,
			DiscountMinor:               0,
			NetFeeMinor:                 baseFee,
			RemainingDeliveries:         0,
			Reason:                      &reason,
			SyntheticOnly:               true,
			CommercialActivationPending: true,
		})
		return
	}

	remaining := int32(max(0, sub.plan.Deliveries-len(sub.orders)))
	if !slices.Contains(sub.plan.StoreIds, storeID) {
		reason := "هذا المتجر غير مشمول في باقة التجربة الحالية."
		httpapi.WriteJSON(w, 200, httpapi.DeliveryStudyOrderFeeResult{
			Covered:                     false,
			OriginalFeeMinor:            baseFee,
			DiscountMinor:               0,
			NetFeeMinor:                 baseFee,
			RemainingDeliveries:         remaining,
			Reason:                      &reason,
			SyntheticOnly:               true,
			CommercialActivationPending: true,
		})
		return
	}
	if int(subtotal) < sub.plan.Minimum {
		reason := "إجمالي الطلب أقل من الحد الأدنى المشمول في الباقة."
		httpapi.WriteJSON(w, 200, httpapi.DeliveryStudyOrderFeeResult{
			Covered:                     false,
			OriginalFeeMinor:            baseFee,
			DiscountMinor:               0,
			NetFeeMinor:                 baseFee,
			RemainingDeliveries:         remaining,
			Reason:                      &reason,
			SyntheticOnly:               true,
			CommercialActivationPending: true,
		})
		return
	}

	next, covered := use(sub, now, orderID, storeID, int(subtotal), true)
	if !covered {
		reason := "تم استهلاك جميع التوصيلات المشمولة في فترة التجربة."
		httpapi.WriteJSON(w, 200, httpapi.DeliveryStudyOrderFeeResult{
			Covered:                     false,
			OriginalFeeMinor:            baseFee,
			DiscountMinor:               0,
			NetFeeMinor:                 baseFee,
			RemainingDeliveries:         0,
			Reason:                      &reason,
			SyntheticOnly:               true,
			CommercialActivationPending: true,
		})
		return
	}
	if consume {
		s.subscriptions[person] = next
		remaining = int32(max(0, next.plan.Deliveries-len(next.orders)))
	}
	httpapi.WriteJSON(w, 200, httpapi.DeliveryStudyOrderFeeResult{
		Covered:                     true,
		OriginalFeeMinor:            baseFee,
		DiscountMinor:               baseFee,
		NetFeeMinor:                 0,
		RemainingDeliveries:         remaining,
		Reason:                      nil,
		SyntheticOnly:               true,
		CommercialActivationPending: true,
	})
}

func (s *Study) SpinDeliveryStudyWheel(w http.ResponseWriter, r *http.Request) {
	person, ok := s.identity.RequirePersonID(w, r)
	if !ok {
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if _, already := s.wheelDraws[person]; already {
		httpapi.WriteError(w, 409)
		return
	}
	// Check the largest possible prize before drawing so remaining budget never biases odds.
	if s.wheelBudget-s.wheelSpent < wheelMaxPrizeUnits {
		httpapi.WriteError(w, 409)
		return
	}
	n, err := rand.Int(rand.Reader, big.NewInt(wheelRollSpace))
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	prize := drawSyntheticWheelPrize(n.Int64())
	s.wheelSpent += prize
	s.wheelDraws[person] = prize
	httpapi.WriteJSON(w, 200, httpapi.DeliveryStudyWheelSpinResult{
		PrizeUnits:                  prize,
		RemainingBudgetUnits:        s.wheelBudget - s.wheelSpent,
		SyntheticOnly:               true,
		CommercialActivationPending: true,
	})
}
