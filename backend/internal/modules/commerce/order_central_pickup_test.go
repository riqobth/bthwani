package commerce

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestMeasuredCentralPickupRequiresExactDestination(t *testing.T) {
	const base = `{"requestId":"12345678-1234-4234-8234-123456789abc","storeId":1,"handoverMethod":"pickup","centralPickup":{"name":"Store","city":"Aden","address":"Street"},"items":[{"itemId":2,"quantity":1,"expected":{"title":"Rice","unit":"400 غ","priceMinor":1000,"currency":"YER"},"measuredQuantity":{"kind":"mass","baseUnit":"غ","requestedBase":400,"basisBase":1000,"rateMinor":2500,"currency":"YER","offerRevision":"1","amountMinor":1000}}]}`
	input, _, _, ok := decodeCreateOrder(strings.NewReader(base))
	if !ok || input.CentralPickup == nil || input.CentralPickup.Address != "Street" {
		t.Fatal("valid measured central pickup rejected")
	}
	for _, bad := range []string{
		strings.Replace(base, `"centralPickup":{"name":"Store","city":"Aden","address":"Street"},`, "", 1),
		strings.Replace(base, `"city":"Aden"`, `"city":""`, 1),
		strings.Replace(base, `"address":"Street"`, `"address":" Street"`, 1),
		strings.Replace(base, `"address":"Street"`, `"address":"Street","address":"Other"`, 1),
		strings.Replace(base, `"centralPickup":`, `"pickupSelection":{"branchId":"12345678-1234-4234-8234-123456789abc","revision":"1"},"centralPickup":`, 1),
		strings.Replace(base, `,"measuredQuantity":{"kind":"mass","baseUnit":"غ","requestedBase":400,"basisBase":1000,"rateMinor":2500,"currency":"YER","offerRevision":"1","amountMinor":1000}`, "", 1),
	} {
		if _, _, _, ok := decodeCreateOrder(strings.NewReader(bad)); ok {
			t.Errorf("invalid central pickup accepted: %s", bad)
		}
	}
	method := httpapi.HandoverMethodPickup
	order := httpapi.Order{HandoverMethod: &method}
	raw, err := json.Marshal(input.CentralPickup)
	if err != nil || attachPickup(&order, raw) != nil || order.CentralPickup == nil || *order.CentralPickup != *input.CentralPickup {
		t.Fatal("central pickup did not survive order projection")
	}
	if attachPickup(&order, []byte(`{"name":"Store","city":"Aden"}`)) == nil {
		t.Fatal("incomplete central pickup projection accepted")
	}
}
