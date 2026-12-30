package promotions

import (
	"encoding/json"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestSyntheticDeliveryScenarioLifecycle(t *testing.T) {
	plan := httpapi.DeliveryStudyPlan{Id: "basic", Name: "Basic", Currency: "YER", Price: 1200, Deliveries: 4, Days: 30,
		Minimum: 0, Fee: 400, Cost: 250, StoreIds: []string{"123"}, Published: true, Revision: 1}
	var input httpapi.DeliveryStudyScenario
	raw := `{"planId":"basic","revision":1,"used":7,"actions":[
 {"kind":"start","day":0,"consent":true,"renewalConsent":true},
 {"kind":"use","day":1,"orderId":"order-1","storeId":"123","subtotal":500,"eligible":true},
 {"kind":"use","day":1,"orderId":"order-1","storeId":"123","subtotal":500,"eligible":true},
 {"kind":"renew","day":30,"consent":true}]}`
	if err := json.Unmarshal([]byte(raw), &input); err != nil {
		t.Fatal(err)
	}
	got, status := evaluate(plan, input)
	if status != 200 || got.Estimate.Covered != 4 || got.Estimate.Savings != 400 || got.Estimate.Margin != 200 ||
		got.Estimate.BreakEven == nil || *got.Estimate.BreakEven != 3 || got.Subscription == nil ||
		got.Subscription.StartsDay != 30 || got.Subscription.EndsDay != 60 || len(got.Subscription.Orders) != 0 {
		t.Fatalf("unexpected scenario: %d %+v", status, got)
	}
	for _, raw := range []string{
		`{"planId":"basic","revision":1,"used":0,"actions":[{"kind":"start","day":0,"consent":false}]}`,
		`{"planId":"basic","revision":1,"used":0,"actions":[{"kind":"start","day":0,"consent":true},{"kind":"use","day":1,"orderId":"order-1","storeId":"456","subtotal":500,"eligible":true}]}`,
		`{"planId":"basic","revision":1,"used":0,"actions":[{"kind":"start","day":0,"consent":true,"renewalConsent":true},{"kind":"cancel","day":1},{"kind":"renew","day":30,"consent":true}]}`,
	} {
		input = httpapi.DeliveryStudyScenario{}
		if err := json.Unmarshal([]byte(raw), &input); err != nil {
			t.Fatal(err)
		}
		if _, status := evaluate(plan, input); status != 409 {
			t.Fatalf("expected conflict, got %d", status)
		}
	}
}
