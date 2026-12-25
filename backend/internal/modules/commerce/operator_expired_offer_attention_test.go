package commerce

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestOperatorExpiredOfferAttention(t *testing.T) {
	const valid = `{"asOf":"2026-12-25T12:00:00Z","more":false,"items":[{"id":9,"storeId":2,"storeName":"متجر","createdAt":"2026-12-24T12:00:00.000001Z"},{"id":3,"storeId":2,"storeName":"متجر","createdAt":"2026-12-24T12:00:00.000002Z"}]}`
	if _, ok := parseOperatorExpiredOfferAttention([]byte(valid)); !ok {
		t.Fatal("valid attention rejected")
	}
	for _, raw := range []string{
		`{"asOf":"2026-12-25T12:00:00Z","more":false,"items":[{"id":2,"storeId":2,"storeName":"s","createdAt":"2026-12-24T12:00:00Z"},{"id":2,"storeId":2,"storeName":"s","createdAt":"2026-12-24T12:00:01Z"}]}`,
		`null`,
		`{"asOf":"2026-12-25T12:00:00Z","more":null,"items":[]}`,
		`{"asOf":"2026-12-25T12:00:00Z","more":true,"items":[]}`,
		`{"asOf":"2026-12-25T12:00:00Z","more":false,"items":null}`,
		`{"asOf":"bad","more":false,"items":[]}`,
		`{"asOf":"2026-12-25T12:00:00Z","more":false,"items":[{"id":0,"storeId":2,"storeName":"s","createdAt":"2026-12-24T12:00:00Z"}]}`,
		`{"asOf":"2026-12-25T12:00:00Z","more":false,"items":[{"id":2,"storeId":2,"storeName":"s","createdAt":"2026-12-24T12:00:00Z"},{"id":1,"storeId":2,"storeName":"s","createdAt":"2026-12-24T12:00:00Z"}]}`,
		`{"asOf":"2026-12-25T12:00:00Z","more":false,"items":[{"id":2,"storeId":2,"storeName":"s","createdAt":"2026-12-24T12:00:00Z","customer":"private"}]}`,
	} {
		if _, ok := parseOperatorExpiredOfferAttention([]byte(raw)); ok {
			t.Errorf("invalid attention accepted: %s", raw)
		}
	}
	for _, status := range []int{401, 403} {
		a := Commerce{requireOperator: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, status)
			return uuid.Nil, false
		}}
		w := httptest.NewRecorder()
		a.GetOperatorExpiredOfferAttention(w, httptest.NewRequest("GET", "/operator/orders/expired-offer-attention", nil))
		if w.Code != status {
			t.Fatalf("expected %d got %d", status, w.Code)
		}
	}
	a := Commerce{requireOperator: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return uuid.New(), true }}
	w := httptest.NewRecorder()
	a.GetOperatorExpiredOfferAttention(w, httptest.NewRequest("GET", "/operator/orders/expired-offer-attention?store=1", nil))
	if w.Code != 400 {
		t.Fatalf("unexpected query accepted: %d", w.Code)
	}
}
