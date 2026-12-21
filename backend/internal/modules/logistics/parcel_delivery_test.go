package logistics

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestParcelDeliveryRejectsInvalidProofBeforeStorage(t *testing.T) {
	a := Logistics{requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("97101000-0000-4000-8000-000000000001"), true
	}}
	for _, body := range []string{
		`{}`, `{"revision":0,"handoffCode":"abcdef12"}`,
		`{"revision":1,"handoffCode":"ABCDEF12"}`, `{"revision":1,"handoffCode":"abcdef12","extra":1}`,
		`{"revision":1,"handoffCode":"abcdef12","handoffCode":"abcdef12"}`,
		`{"revision":1,"handoffCode":12345678}`,
	} {
		req := httptest.NewRequest(http.MethodPost, "/logistics/parcels/7/confirm-delivery", strings.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		res := httptest.NewRecorder()
		a.ConfirmCustomerParcelDelivery(res, req, 7)
		if res.Code != 400 {
			t.Fatalf("invalid input returned %d", res.Code)
		}
	}
}

func TestParcelDeliveryRequiresIdentity(t *testing.T) {
	a := Logistics{requireLinkedSubject: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
		httpapi.WriteError(w, 401)
		return uuid.Nil, false
	}}
	res := httptest.NewRecorder()
	a.ConfirmCustomerParcelDelivery(res, httptest.NewRequest(http.MethodPost, "/", nil), 7)
	if res.Code != 401 {
		t.Fatalf("expected 401, got %d", res.Code)
	}
}
