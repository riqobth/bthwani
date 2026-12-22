package inventory

import (
	"github.com/google/uuid"
	"testing"
)

func TestValidAssemblyReceipt(t *testing.T) {
	request := uuid.New()
	valid := assemblyReceipt{RequestID: request, StoreID: 7, RecipeID: uuid.New(), OutputItemID: 9, Bundles: 2,
		Movements: []assemblyMovement{
			{StockID: uuid.New(), Kind: "assembly_out", Quantity: 4, Before: 10, After: 6},
			{StockID: uuid.New(), Kind: "assembly_in", Quantity: 2, Before: 0, After: 2},
		}}
	if !validAssemblyReceipt(valid, 7, request) {
		t.Fatal("valid receipt rejected")
	}
	tracked := valid
	tracked.LotTrace = &assemblyLotTrace{
		Output: assemblyLot{LotID: uuid.New(), Code: "OUT", ExpiresOn: "2026-12-25"},
		Inputs: []assemblyInputLot{{assemblyLot: assemblyLot{LotID: uuid.New(), Code: "A", ExpiresOn: "2026-12-25"}, StockID: valid.Movements[0].StockID, Quantity: 4}},
	}
	if !validAssemblyReceipt(tracked, 7, request) {
		t.Fatal("valid tracked receipt rejected")
	}
	tracked.LotTrace.Inputs[0].Quantity = 3
	if validAssemblyReceipt(tracked, 7, request) {
		t.Fatal("unbalanced tracked receipt accepted")
	}
	cases := []assemblyReceipt{}
	v := valid
	v.StoreID = 8
	cases = append(cases, v)
	v = valid
	v.Bundles = 3
	cases = append(cases, v)
	v = valid
	v.Movements = []assemblyMovement{valid.Movements[0], valid.Movements[0]}
	cases = append(cases, v)
	v = valid
	v.Movements = append([]assemblyMovement(nil), valid.Movements...)
	v.Movements[0].After = 5
	cases = append(cases, v)
	for i, c := range cases {
		if validAssemblyReceipt(c, 7, request) {
			t.Fatalf("invalid receipt %d accepted", i)
		}
	}
}
