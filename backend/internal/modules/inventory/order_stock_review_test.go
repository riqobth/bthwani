package inventory

import (
	"fmt"
	"testing"

	"github.com/google/uuid"
)

func TestValidOrderStockReview(t *testing.T) {
	lot := reviewedStockLot{LotID: uuid.MustParse("11111111-1111-4111-8111-111111111111"), Code: "A", Unit: "piece", ExpiresOn: "2020-01-01", Quantity: 2}
	valid := orderStockReview{OrderID: 8, Lots: []reviewedStockLot{lot}}
	if !validOrderStockReview(valid, 8, nil) || validOrderStockReview(valid, 9, nil) || validOrderStockReview(valid, 8, &lot.LotID) {
		t.Fatal("order or cursor scope was not enforced")
	}
	for _, change := range []func(*reviewedStockLot){
		func(v *reviewedStockLot) { v.LotID = uuid.Nil },
		func(v *reviewedStockLot) { v.Code = "" },
		func(v *reviewedStockLot) { v.Unit = " piece" },
		func(v *reviewedStockLot) { v.ExpiresOn = "2020-02-30" },
		func(v *reviewedStockLot) { v.Quantity = 0 },
	} {
		bad := lot
		change(&bad)
		if validOrderStockReview(orderStockReview{OrderID: 8, Lots: []reviewedStockLot{bad}}, 8, nil) {
			t.Fatalf("accepted invalid lot: %+v", bad)
		}
	}
	page := orderStockReview{OrderID: 8, Lots: []reviewedStockLot{}}
	for i := 1; i <= 100; i++ {
		item := lot
		item.LotID = uuid.MustParse(fmt.Sprintf("00000000-0000-4000-8000-%012d", i))
		page.Lots = append(page.Lots, item)
	}
	last := page.Lots[99].LotID
	page.Next = &last
	if !validOrderStockReview(page, 8, nil) {
		t.Fatal("valid paginated review rejected")
	}
	page.Lots = page.Lots[:99]
	if validOrderStockReview(page, 8, nil) {
		t.Fatal("short page accepted a continuation")
	}
}
