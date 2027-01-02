package merchants

import (
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDirectStoreOwnershipReceiptShape(t *testing.T) {
	raw := []byte(`{"requestId":"00000000-0000-4000-8000-000000000001","storeId":7,"fromMerchantId":10,"toMerchantId":20,"revision":"4","actorPersonId":30,"recordedAt":"2027-01-02T00:00:00Z","fromVerificationRef":null,"fromConsentRef":null,"toVerificationRef":null,"toConsentRef":null,"obligationsReviewRef":null,"operatorConfirmed":true,"obligationsSnapshot":"{\"orders\":[],\"cashCustody\":[],\"unpaidInvoices\":[]}","reason":"نقل ملكية"}`)
	value, status := decodeThresholdResponse[httpapi.StoreOwnershipTransferReceipt](raw, nil, transferReceiptFields, nullableTransferReceiptFields,
		func(v httpapi.StoreOwnershipTransferReceipt) bool { return validTransferReceipt(v, 7) })
	if status != 200 || value.OperatorConfirmed == nil || !*value.OperatorConfirmed {
		t.Fatalf("direct receipt failed validation with status %d: %#v", status, value)
	}
}
