package fulfillment

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	fulfillmentqueries "github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestMerchantCaptainSelectionAuthAndValidation(t *testing.T) {
	deny := func(status int) func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, status)
			return uuid.Nil, false
		}
	}
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("93502000-0000-4000-8000-000000000001"), true
	}

	t.Run("list candidates requires linked subject", func(t *testing.T) {
		f := Fulfillment{linkedSubject: deny(401)}
		rec := httptest.NewRecorder()
		f.ListStoreBthwaniCandidates(rec, httptest.NewRequest(http.MethodGet, "/stores/1/bthwani-candidates", nil), 1)
		if rec.Code != 401 {
			t.Fatalf("expected 401, got %d", rec.Code)
		}
	})

	t.Run("list candidates rejects invalid store id", func(t *testing.T) {
		f := Fulfillment{linkedSubject: allow}
		rec := httptest.NewRecorder()
		f.ListStoreBthwaniCandidates(rec, httptest.NewRequest(http.MethodGet, "/stores/0/bthwani-candidates", nil), 0)
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})

	t.Run("offer captain validates payload and ids", func(t *testing.T) {
		f := Fulfillment{linkedSubject: allow}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/stores/1/orders/2/offer-captain", bytes.NewBufferString(`{"revision":0,"captainPersonId":3}`))
		f.OfferOrderToBthwaniCaptain(rec, req, 1, 2)
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
		rec = httptest.NewRecorder()
		req = httptest.NewRequest(http.MethodPost, "/stores/1/orders/2/offer-captain", bytes.NewBufferString(`{"revision":1,"captainPersonId":0}`))
		f.OfferOrderToBthwaniCaptain(rec, req, 1, 2)
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})

	t.Run("reoffer automatic validates payload", func(t *testing.T) {
		f := Fulfillment{linkedSubject: allow}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, "/stores/1/orders/2/reoffer-automatic", bytes.NewBufferString(`{"revision":0}`))
		f.ReofferOrderAutomatic(rec, req, 1, 2)
		if rec.Code != 400 {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})
}

func TestBuildCaptainTaskTargetedFlag(t *testing.T) {
	offered := buildCaptainTask(fulfillmentqueries.CaptainTasksRow{
		OrderID: 1, StoreID: 2, Stage: "offered", Revision: 3, OfferSeconds: 120, Targeted: pgtype.Bool{Bool: true, Valid: true},
	}, false, false)
	if offered.Targeted == nil || !*offered.Targeted {
		t.Fatalf("expected targeted=true on targeted open offer, got %#v", offered.Targeted)
	}
	automatic := buildCaptainTask(fulfillmentqueries.CaptainTasksRow{
		OrderID: 1, StoreID: 2, Stage: "offered", Revision: 3, OfferSeconds: 120, Targeted: pgtype.Bool{Bool: false, Valid: true},
	}, false, false)
	if automatic.Targeted != nil {
		t.Fatalf("expected targeted omitted on automatic offer, got %#v", automatic.Targeted)
	}
	assigned := buildCaptainTask(fulfillmentqueries.CaptainTasksRow{
		OrderID: 1, StoreID: 2, Stage: "assigned", Revision: 4, Targeted: pgtype.Bool{Bool: true, Valid: true},
	}, false, false)
	if assigned.Targeted != nil {
		t.Fatalf("expected targeted omitted on non-offered stage, got %#v", assigned.Targeted)
	}
}
