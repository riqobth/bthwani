package commerce

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestDeliveryThresholdReviewRoundTrip(t *testing.T) {
	base := `{"requestId":"00000000-0000-4000-8000-000000000001","storeId":1,"items":[{"itemId":2,"quantity":1,"expected":{"title":"Bread","unit":"unit","priceMinor":100,"currency":"USD"}}],"expectedTotalMinor":100,"handoverMethod":"delivery","deliveryDestination":{"serviceAreaId":1,"address":"Street","recipientName":"Name"}`
	input, _, _, ok := decodeCreateOrder(strings.NewReader(base + `,"deliveryThresholdReview":{"version":2,"platformVersion":3}}`))
	if !ok || input.DeliveryThresholdReview == nil || input.DeliveryThresholdReview.Version != 2 || input.DeliveryThresholdReview.PlatformVersion != 3 {
		t.Fatal("review was not retained")
	}
	body, err := checkoutBody(input)
	var saved map[string]json.RawMessage
	if err != nil || json.Unmarshal(body, &saved) != nil || saved["deliveryThresholdReview"] == nil {
		t.Fatal("review was not persisted")
	}
	for _, value := range []string{`null`, `{"version":0,"platformVersion":3}`, `{"version":2,"platformVersion":0}`, `{"version":2,"platformVersion":3,"extra":1}`, `{"version":2}`} {
		if _, _, _, ok := decodeCreateOrder(strings.NewReader(base + `,"deliveryThresholdReview":` + value + `}`)); ok {
			t.Fatalf("invalid review accepted: %s", value)
		}
	}
}
