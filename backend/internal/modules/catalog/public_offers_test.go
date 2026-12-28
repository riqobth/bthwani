package catalog

import (
	"encoding/json"
	"testing"

	"github.com/google/uuid"
)

func TestPublicOfferOmitsStockBalances(t *testing.T) {
	const raw = `{"id":1,"storeId":2,"title":"Tea","unit":"piece","priceMinor":10,"currency":"YER","stockQty":12,"centralStockQty":0,"pickupStock":[{"branchId":"00000000-0000-4000-8000-000000000001","stockQty":12}]}`
	var snapshot stockSnapshotOffer
	if err := json.Unmarshal([]byte(raw), &snapshot); err != nil {
		t.Fatal(err)
	}
	public := snapshot.public()
	if public.CentralPickup || len(public.PickupBranchIds) != 1 ||
		public.PickupBranchIds[0] != uuid.MustParse("00000000-0000-4000-8000-000000000001") {
		t.Fatalf("incorrect pickup projection: %+v", public)
	}
	encoded, err := json.Marshal(public)
	if err != nil {
		t.Fatal(err)
	}
	var fields map[string]any
	if err := json.Unmarshal(encoded, &fields); err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{"stockQty", "centralStockQty", "pickupStock"} {
		if _, exists := fields[key]; exists {
			t.Fatalf("public offer contains %s", key)
		}
	}
	if snapshot.StockQty != 12 {
		t.Fatal("internal stock snapshot was modified")
	}
}

func TestPublicMeasuredOfferOmitsStockBalances(t *testing.T) {
	const raw = `{"storeId":2,"itemId":1,"title":"Rice","kind":"mass","baseUnit":"غ","basisBase":1000,"rateMinor":10,"currency":"YER","revision":"1","availableBase":5000,"centralAvailableBase":5000,"pickupStock":[]}`
	var snapshot measuredStockSnapshot
	if err := json.Unmarshal([]byte(raw), &snapshot); err != nil {
		t.Fatal(err)
	}
	public := snapshot.public()
	if !public.CentralPickup || public.PickupBranchIds == nil {
		t.Fatalf("incorrect pickup projection: %+v", public)
	}
	encoded, err := json.Marshal(public)
	if err != nil {
		t.Fatal(err)
	}
	var fields map[string]any
	if err := json.Unmarshal(encoded, &fields); err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{"availableBase", "centralAvailableBase", "pickupStock"} {
		if _, exists := fields[key]; exists {
			t.Fatalf("public measured offer contains %s", key)
		}
	}
}
