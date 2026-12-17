package commerce

import (
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestReturnProjectionRequiresAnAcknowledgedSoldLine(t *testing.T) {
	ack := time.Date(2026, 1, 2, 11, 0, 0, 0, time.UTC)
	received := ack.Add(time.Hour)
	inspection := received.Add(time.Minute)
	condition := httpapi.ReturnInspectionCondition("damaged")
	base := httpapi.Order{Id: 19, Items: []httpapi.OrderLineItem{{ItemId: 3, Quantity: 2}},
		AfterDeliveryReview: &httpapi.AfterDeliveryReview{OrderId: 19, Reason: "damaged_item", SubmittedAt: ack.Add(-time.Minute), AcknowledgedAt: &ack}}
	row := httpapi.ReturnInspection{OrderId: 19, ItemId: 3, Quantity: 1, ReceivedAt: received, InspectedAt: &inspection, Condition: &condition}
	for _, tc := range []struct {
		name string
		edit func(*httpapi.Order, *[]httpapi.ReturnInspection)
	}{
		{"acknowledgement removed", func(o *httpapi.Order, _ *[]httpapi.ReturnInspection) {
			o.AfterDeliveryReview = nil
		}},
		{"missing item cannot be received", func(o *httpapi.Order, _ *[]httpapi.ReturnInspection) {
			review := *o.AfterDeliveryReview
			review.Reason = "missing_item"
			o.AfterDeliveryReview = &review
		}},
		{"different order", func(_ *httpapi.Order, r *[]httpapi.ReturnInspection) { (*r)[0].OrderId = 20 }},
		{"not a sold item", func(_ *httpapi.Order, r *[]httpapi.ReturnInspection) { (*r)[0].ItemId = 4 }},
		{"more than sold", func(_ *httpapi.Order, r *[]httpapi.ReturnInspection) { (*r)[0].Quantity = 3 }},
		{"earlier than acknowledgement", func(_ *httpapi.Order, r *[]httpapi.ReturnInspection) { (*r)[0].ReceivedAt = ack.Add(-time.Second) }},
		{"inspection without time", func(_ *httpapi.Order, r *[]httpapi.ReturnInspection) { (*r)[0].InspectedAt = nil }},
		{"duplicate physical receipt", func(_ *httpapi.Order, r *[]httpapi.ReturnInspection) { *r = append(*r, (*r)[0]) }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			order, rows := base, []httpapi.ReturnInspection{row}
			tc.edit(&order, &rows)
			raw, err := json.Marshal(rows)
			if err != nil {
				t.Fatal(err)
			}
			if attachReturnInspections(&order, raw) == nil || order.ReturnedItems != nil {
				t.Fatal("inconsistent receipt was exposed")
			}
		})
	}
}

func TestReturnCommandsRejectInvalidInputBeforeInventoryRead(t *testing.T) {
	api := Commerce{requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("a1111111-1111-4111-8111-111111111111"), true
	}}
	for _, body := range []string{
		`{"action":"approve_refund"}`,
		`{"action":"receive","quantity":1,"condition":"damaged"}`,
		`{"action":"receive","quantity":0}`,
		`{"action":"receive","quantity":1.5}`,
		`{"action":"inspect","condition":2}`,
		`{"action":"inspect","condition":"refunded"}`,
		`{"action":"inspect","condition":"damaged","quantity":1}`,
	} {
		w := httptest.NewRecorder()
		r := httptest.NewRequest(http.MethodPut, "/stores/7/orders/19/returns/3", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		api.RecordReturnInspection(w, r, 7, 19, 3)
		if w.Code != 400 {
			t.Fatalf("return command was not rejected: %s", body)
		}
	}
}

func TestReviewReadbackDoesNotFabricateAcknowledgement(t *testing.T) {
	for _, tc := range []struct {
		name, raw string
		err       error
		want      int
	}{
		{"storage unavailable", "", errors.New("private diagnostic"), 503},
		{"invalid review", "400", nil, 400},
		{"different order", `{"orderId":20,"reason":"wrong_item","submittedAt":"2026-12-17T01:00:00Z","acknowledgedAt":"2026-12-17T02:00:00Z"}`, nil, 503},
		{"pending acknowledgement", `{"orderId":19,"reason":"wrong_item","submittedAt":"2026-12-17T01:00:00Z","acknowledgedAt":null}`, nil, 503},
		{"earlier acknowledgement", `{"orderId":19,"reason":"wrong_item","submittedAt":"2026-12-17T03:00:00Z","acknowledgedAt":"2026-12-17T02:00:00Z"}`, nil, 503},
	} {
		t.Run(tc.name, func(t *testing.T) {
			w := httptest.NewRecorder()
			writeAfterDeliveryResult(w, []byte(tc.raw), tc.err, 19, true)
			if w.Code != tc.want || strings.Contains(w.Body.String(), "diagnostic") || strings.Contains(w.Body.String(), "orderId") {
				t.Fatalf("unproven acknowledgement escaped: %d", w.Code)
			}
		})
	}
}
