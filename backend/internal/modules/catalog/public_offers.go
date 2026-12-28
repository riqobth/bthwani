package catalog

import (
	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// Stock snapshots are used inside the service to evaluate a requested quantity.
// Only the public projection may cross the HTTP boundary.
type stockSnapshotOffer struct {
	httpapi.PublicCatalogItem
	StockQty        int32  `json:"stockQty"`
	CentralStockQty *int32 `json:"centralStockQty"`
	PickupStock     []struct {
		BranchID uuid.UUID `json:"branchId"`
		StockQty int32     `json:"stockQty"`
	} `json:"pickupStock"`
}

func (o stockSnapshotOffer) public() httpapi.PublicCatalogItem {
	out := o.PublicCatalogItem
	out.CentralPickup = o.StockQty > 0
	if o.CentralStockQty != nil {
		out.CentralPickup = *o.CentralStockQty > 0
	}
	out.PickupBranchIds = make([]uuid.UUID, 0, len(o.PickupStock))
	for _, branch := range o.PickupStock {
		if branch.StockQty > 0 {
			out.PickupBranchIds = append(out.PickupBranchIds, branch.BranchID)
		}
	}
	return out
}

func publicOffers(rows []stockSnapshotOffer) []httpapi.PublicCatalogItem {
	out := make([]httpapi.PublicCatalogItem, 0, len(rows))
	for _, row := range rows {
		out = append(out, row.public())
	}
	return out
}

type measuredStockSnapshot struct {
	httpapi.VariableOffer
	AvailableBase        int32 `json:"availableBase"`
	CentralAvailableBase int32 `json:"centralAvailableBase"`
	PickupStock          []struct {
		BranchID      uuid.UUID `json:"branchId"`
		AvailableBase int32     `json:"availableBase"`
	} `json:"pickupStock"`
}

func (o measuredStockSnapshot) public() httpapi.VariableOffer {
	out := o.VariableOffer
	out.CentralPickup = o.CentralAvailableBase > 0
	out.PickupBranchIds = make([]uuid.UUID, 0, len(o.PickupStock))
	for _, branch := range o.PickupStock {
		if branch.AvailableBase > 0 {
			out.PickupBranchIds = append(out.PickupBranchIds, branch.BranchID)
		}
	}
	return out
}
