package fulfillment

import (
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgtype"
	fulfillmentqueries "github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
)

func TestDecodeAvailability(t *testing.T) {
	for _, raw := range []string{`{"revision":"1","minutes":0}`, `{"revision":"1","minutes":1440}`} {
		if _, _, ok := decodeAvailability(strings.NewReader(raw)); !ok {
			t.Errorf("rejected %s", raw)
		}
	}
	for _, raw := range []string{`{"revision":"01","minutes":1}`, `{"revision":"1","minutes":-1}`, `{"revision":"1","minutes":1441}`, `{"revision":"1","minutes":1.5}`, `{"revision":"1","minutes":0,"minutes":1}`, `{"revision":"1","minutes":30,"personId":2}`} {
		if _, _, ok := decodeAvailability(strings.NewReader(raw)); ok {
			t.Errorf("accepted %s", raw)
		}
	}
}

func TestBuildCaptainTaskDestinationPrivacy(t *testing.T) {
	base := fulfillmentqueries.CaptainTasksRow{
		OrderID:                 11,
		DeliverySource:          pgtype.Text{String: "bthwani", Valid: true},
		HandoffCode:             "0123abcd",
		StoreID:                 7,
		Revision:                4,
		OfferSeconds:            180,
		DeliveryServiceAreaID:   pgtype.Int8{Int64: 9, Valid: true},
		DeliveryCityName:        pgtype.Text{String: "صنعاء", Valid: true},
		DeliveryServiceAreaName: pgtype.Text{String: "السبعين", Valid: true},
		DeliveryAddress:         "شارع الستين",
		RecipientName:           "عميل تجريبي",
	}

	offered := base
	offered.Stage = "offered"
	if buildCaptainTask(offered, false, false).DeliverySource != nil {
		t.Fatal("legacy projection unexpectedly includes source")
	}
	task := buildCaptainTask(offered, true, true)
	if task.DeliverySource == nil || *task.DeliverySource != "bthwani" || task.HandoffCode != nil {
		t.Fatal("offer must show the selected pool without proof")
	}
	if task.DeliveryArea == nil || task.DeliveryArea.ServiceAreaId != 9 || task.DeliveryArea.CityName != "صنعاء" || task.DeliveryArea.ServiceAreaName != "السبعين" {
		t.Fatalf("expected coarse deliveryArea on offered task, got %+v", task.DeliveryArea)
	}
	if task.DeliveryDestination != nil {
		t.Fatalf("expected no private deliveryDestination on offered task, got %+v", task.DeliveryDestination)
	}

	for _, stage := range []string{"assigned", "authorized", "picked_up"} {
		row := base
		row.Stage = stage
		row.DeliverySource.String = "store"
		got := buildCaptainTask(row, true, true)
		if got.DeliverySource == nil || *got.DeliverySource != "store" || (got.HandoffCode != nil) != (stage == "picked_up") {
			t.Fatalf("unexpected source or proof visibility at %s", stage)
		}
		if got.DeliveryArea != nil {
			t.Fatalf("stage %s must omit deliveryArea, got %+v", stage, got.DeliveryArea)
		}
		if got.DeliveryDestination == nil || got.DeliveryDestination.Address != "شارع الستين" || got.DeliveryDestination.RecipientName != "عميل تجريبي" {
			t.Fatalf("stage %s expected full deliveryDestination, got %+v", stage, got.DeliveryDestination)
		}
	}

	legacy := fulfillmentqueries.CaptainTasksRow{
		OrderID:      12,
		StoreID:      7,
		Stage:        "offered",
		Revision:     2,
		OfferSeconds: 90,
	}
	gotLegacy := buildCaptainTask(legacy, true, true)
	if gotLegacy.DeliverySource != nil || gotLegacy.DeliveryArea != nil || gotLegacy.DeliveryDestination != nil {
		t.Fatalf("legacy order must omit destination fields, got area=%+v dest=%+v", gotLegacy.DeliveryArea, gotLegacy.DeliveryDestination)
	}
}

func TestCaptainPickupLocationVisibility(t *testing.T) {
	row := fulfillmentqueries.CaptainTasksRow{PickupStoreName: "Store", PickupCity: "Aden", PickupAddress: "Main Street"}
	for _, stage := range []string{"offered", "assigned", "authorized", "picked_up"} {
		row.Stage = stage
		for _, opt := range []bool{false, true} {
			got := buildCaptainTask(row, false, opt).PickupLocation
			want := opt && (stage == "assigned" || stage == "authorized")
			if (got != nil) != want {
				t.Fatalf("stage %s opt %v: %+v", stage, opt, got)
			}
			if got != nil && (got.Name != "Store" || got.City != "Aden" || got.Address != "Main Street") {
				t.Fatal(got)
			}
		}
	}
	row.Stage = "assigned"
	row.PickupAddress = ""
	if buildCaptainTask(row, false, true).PickupLocation != nil {
		t.Fatal("partial location")
	}
}

func TestCaptainTaskBinding(t *testing.T) {
	row := fulfillmentqueries.CaptainTasksRow{
		Stage: "offered", Targeted: pgtype.Bool{Bool: true, Valid: true},
		VehicleBinding: []byte(`{"vehicleId":7,"selectionRevision":2,"identityRevision":1}`),
	}
	task := buildCaptainTask(row, false, false)
	if !applyCaptainTaskBinding(row, &task) || task.VehicleId == nil || *task.VehicleId != 7 ||
		task.SelectionRevision == nil || *task.SelectionRevision != 2 ||
		task.IdentityRevision == nil || *task.IdentityRevision != 1 {
		t.Fatal("expected complete targeted binding")
	}
	for _, raw := range []string{`{}`, `{"vehicleId":7,"selectionRevision":2}`,
		`{"vehicleId":0,"selectionRevision":2,"identityRevision":1}`,
		`{"vehicleId":7,"selectionRevision":0,"identityRevision":1}`,
		`{"vehicleId":7,"selectionRevision":2,"identityRevision":0}`} {
		row.VehicleBinding = []byte(raw)
		if applyCaptainTaskBinding(row, &task) {
			t.Errorf("accepted invalid binding %s", raw)
		}
	}
	row.VehicleBinding = []byte(`{"vehicleId":7,"selectionRevision":2,"identityRevision":1}`)
	row.Targeted = pgtype.Bool{Bool: false, Valid: true}
	if applyCaptainTaskBinding(row, &task) {
		t.Fatal("automatic offer unexpectedly exposed a binding")
	}
}
