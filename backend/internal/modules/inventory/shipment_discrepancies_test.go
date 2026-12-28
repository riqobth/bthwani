package inventory

import (
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestValidDiscrepancy(t *testing.T) {
	shipment := uuid.MustParse("00000000-0000-4000-8000-000000000010")
	id := uuid.MustParse("00000000-0000-4000-8000-000000000020")
	lot := uuid.MustParse("00000000-0000-4000-8000-000000000030")
	ev := uuid.MustParse("00000000-0000-4000-8000-000000000040")
	now := time.Now().UTC()
	reviewer := "12"
	note := "Approved after count"
	mov := "99"
	untracked := true
	falseVal := false

	pending := httpapi.StockShipmentDiscrepancy{
		Id:         id,
		ShipmentId: shipment,
		StoreId:    1,
		ItemId:     2,
		Kind:       httpapi.StockShipmentDiscrepancyKindDamaged,
		Quantity:   3,
		Reason:     "Broken seal",
		Status:     httpapi.StockShipmentDiscrepancyStatusPendingReview,
		ReportedBy: "10",
		ReportedAt: now,
		LotId:      &lot,
	}
	if !validDiscrepancy(pending, 1, 2, shipment) {
		t.Fatal("expected valid pending damaged discrepancy")
	}

	approvedOver := pending
	approvedOver.Kind = httpapi.StockShipmentDiscrepancyKindOver
	approvedOver.LotId = nil
	approvedOver.Status = httpapi.StockShipmentDiscrepancyStatusApproved
	approvedOver.ReviewedBy = &reviewer
	approvedOver.ReviewedAt = &now
	approvedOver.ReviewNote = &note
	approvedOver.MovementId = &mov
	if !validDiscrepancy(approvedOver, 1, 2, shipment) {
		t.Fatal("expected valid approved over discrepancy")
	}

	approvedShort := pending
	approvedShort.Kind = httpapi.StockShipmentDiscrepancyKindShort
	approvedShort.Status = httpapi.StockShipmentDiscrepancyStatusApproved
	approvedShort.ReviewedBy = &reviewer
	approvedShort.ReviewedAt = &now
	approvedShort.ReviewNote = &note
	approvedShort.ShipmentEventId = &ev
	if !validDiscrepancy(approvedShort, 1, 2, shipment) {
		t.Fatal("expected valid approved short discrepancy")
	}

	cases := []struct {
		name string
		edit func(d *httpapi.StockShipmentDiscrepancy)
	}{
		{"over with lot", func(d *httpapi.StockShipmentDiscrepancy) { d.Kind = httpapi.StockShipmentDiscrepancyKindOver }},
		{"over with untracked", func(d *httpapi.StockShipmentDiscrepancy) { d.Kind = httpapi.StockShipmentDiscrepancyKindOver; d.LotId = nil; d.Untracked = &untracked }},
		{"lot and untracked", func(d *httpapi.StockShipmentDiscrepancy) { d.Untracked = &untracked }},
		{"untracked false", func(d *httpapi.StockShipmentDiscrepancy) { d.LotId = nil; d.Untracked = &falseVal }},
		{"pending with review note", func(d *httpapi.StockShipmentDiscrepancy) { d.ReviewNote = &note }},
		{"approved without reviewer", func(d *httpapi.StockShipmentDiscrepancy) { d.Status = httpapi.StockShipmentDiscrepancyStatusApproved; d.ReviewNote = &note; d.ReviewedAt = &now }},
		{"whitespace reason", func(d *httpapi.StockShipmentDiscrepancy) { d.Reason = " padded " }},
		{"invalid kind", func(d *httpapi.StockShipmentDiscrepancy) { d.Kind = "lost" }},
		{"invalid reporter", func(d *httpapi.StockShipmentDiscrepancy) { d.ReportedBy = "0" }},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			bad := pending
			tc.edit(&bad)
			if validDiscrepancy(bad, 1, 2, shipment) {
				t.Fatalf("expected invalid discrepancy for %s", tc.name)
			}
		})
	}
}
