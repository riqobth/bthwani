package finance

import (
	"encoding/json"
	"time"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type inspectedRefundScope struct {
	orderID, itemID int64
	partial         bool
	readback        bool
	requestID       uuid.UUID
	version         string
	reason          string
}

// Validate the database result before acknowledging a financial action or
// returning another role's readback. A failed acknowledgement can be retried
// with the original request identity.
func (s inspectedRefundScope) valid(raw []byte) bool {
	var fields map[string]json.RawMessage
	if json.Unmarshal(raw, &fields) != nil || fields == nil {
		return false
	}
	var v struct {
		Status               string    `json:"status"`
		OrderID              int64     `json:"orderId"`
		ItemID               int64     `json:"itemId"`
		Currency             string    `json:"currency"`
		AmountMinor          int64     `json:"amountMinor"`
		WalletMinor          int64     `json:"walletMinor"`
		CashMinor            int64     `json:"cashMinor"`
		MerchantMinor        int64     `json:"merchantMinor"`
		FundingReversalMinor int64     `json:"fundingReversalMinor"`
		PlatformMinor        int64     `json:"platformMinor"`
		HoldEntryID          int64     `json:"holdEntryId"`
		SettlementEntryID    int64     `json:"settlementEntryId"`
		RefundEntryID        int64     `json:"refundEntryId"`
		EvidenceVersion      string    `json:"evidenceVersion"`
		RequestID            string    `json:"requestId"`
		Reason               string    `json:"reason"`
		RecordedAt           time.Time `json:"recordedAt"`
		SoldQuantity         int64     `json:"soldQuantity"`
		ReturnedQuantity     int64     `json:"returnedQuantity"`
	}
	if json.Unmarshal(raw, &v) != nil || v.OrderID != s.orderID || v.ItemID != s.itemID ||
		!httpapi.ValidSafeID(v.OrderID) || !httpapi.ValidSafeID(v.ItemID) ||
		!httpapi.ValidCurrencyCodeSyntax(v.Currency) || !httpapi.ValidSafeID(v.AmountMinor) {
		return false
	}
	keys := []string{"status", "orderId", "itemId", "currency", "amountMinor"}
	if s.partial {
		keys = append(keys, "soldQuantity", "returnedQuantity")
		if !httpapi.ValidSafeID(v.SoldQuantity) || !httpapi.ValidSafeID(v.ReturnedQuantity) || v.ReturnedQuantity > v.SoldQuantity {
			return false
		}
	}
	if s.readback {
		keys = append(keys, "refundEntryId", "recordedAt")
		if v.Status != "recorded" || !httpapi.ValidSafeID(v.RefundEntryID) || v.RecordedAt.IsZero() {
			return false
		}
	} else {
		keys = append(keys, "walletMinor", "cashMinor", "merchantMinor", "platformMinor",
			"holdEntryId", "settlementEntryId", "evidenceVersion")
		if v.WalletMinor != v.AmountMinor || v.CashMinor != 0 || v.MerchantMinor < 0 ||
			v.MerchantMinor > v.AmountMinor || v.PlatformMinor != v.AmountMinor-v.MerchantMinor ||
			!httpapi.ValidSafeID(v.HoldEntryID) || !httpapi.ValidSafeID(v.SettlementEntryID) ||
			v.HoldEntryID == v.SettlementEntryID || !inspectedRefundVersion.MatchString(v.EvidenceVersion) {
			return false
		}
		if v.Status == "recorded" {
			keys = append(keys, "requestId", "reason", "refundEntryId", "recordedAt")
			id, ok := httpapi.ParseCanonicalUUID(v.RequestID)
			reason := "full_return_verified"
			if s.partial {
				reason = "partial_return_verified"
			}
			if !ok || v.Reason != reason || !httpapi.ValidSafeID(v.RefundEntryID) ||
				v.RefundEntryID == v.HoldEntryID || v.RefundEntryID == v.SettlementEntryID || v.RecordedAt.IsZero() {
				return false
			}
			if s.requestID != uuid.Nil && (id != s.requestID || v.EvidenceVersion != s.version || v.Reason != s.reason) {
				return false
			}
		} else if v.Status != "eligible" || s.requestID != uuid.Nil {
			return false
		}
	}
	if _, ok := fields["fundingReversalMinor"]; ok && !s.readback {
		if v.FundingReversalMinor < 0 || v.FundingReversalMinor > 9007199254740991 {
			return false
		}
		keys = append(keys, "fundingReversalMinor")
	}
	if len(fields) != len(keys) {
		return false
	}
	for _, key := range keys {
		value, ok := fields[key]
		if !ok || string(value) == "null" {
			return false
		}
	}
	return true
}
