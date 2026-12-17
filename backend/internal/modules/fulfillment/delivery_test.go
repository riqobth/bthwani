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
	if buildCaptainTask(offered, false).DeliverySource != nil {
		t.Fatal("legacy projection unexpectedly includes source")
	}
	task := buildCaptainTask(offered, true)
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
		got := buildCaptainTask(row, true)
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
	gotLegacy := buildCaptainTask(legacy, true)
	if gotLegacy.DeliverySource != nil || gotLegacy.DeliveryArea != nil || gotLegacy.DeliveryDestination != nil {
		t.Fatalf("legacy order must omit destination fields, got area=%+v dest=%+v", gotLegacy.DeliveryArea, gotLegacy.DeliveryDestination)
	}
}
