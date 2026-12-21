package finance

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDecodeCodRequest(t *testing.T) {
	validID := uuid.New()
	if got, ok := decodeCodRequest(strings.NewReader(`{"requestId":"` + validID.String() + `"}`)); !ok || got != validID {
		t.Fatalf("expected valid uuid %s, got %s ok=%v", validID, got, ok)
	}
	for _, body := range []string{
		`{}`,
		`{"requestId":""}`,
		`{"requestId":"00000000-0000-0000-0000-000000000000"}`,
		`{"requestId":"not-a-uuid"}`,
		`{"requestId":"` + validID.String() + `","extra":"x"}`,
	} {
		if _, ok := decodeCodRequest(strings.NewReader(body)); ok {
			t.Fatalf("expected invalid body rejected: %s", body)
		}
	}
}

func TestValidCodCustodyRecord(t *testing.T) {
	now := time.Now().UTC()
	entryID := int64(22)
	collected := httpapi.CodCustodyRecord{
		OrderId:         1,
		CaptainPersonId: 2,
		StoreId:         3,
		Currency:        "YER",
		AmountMinor:     1500,
		Status:          httpapi.Collected,
		CollectEntryId:  11,
		CollectedAt:     now,
	}
	if !validCodCustodyRecord(collected) {
		t.Fatal("expected valid collected record")
	}
	badCollected := collected
	badCollected.HandoverEntryId = &entryID
	if validCodCustodyRecord(badCollected) {
		t.Fatal("expected collected record with handoverEntryId rejected")
	}
	handed := collected
	handed.Status = httpapi.HandedOver
	if validCodCustodyRecord(handed) {
		t.Fatal("expected handed_over record without handover fields rejected")
	}
	handed.HandoverEntryId = &entryID
	handed.HandedOverAt = &now
	if !validCodCustodyRecord(handed) {
		t.Fatal("expected valid handed_over record")
	}
}

func TestCodCustodyHandlersRejectBadInputBeforeDB(t *testing.T) {
	sub := uuid.New()
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return sub, true }
	deny := func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
		httpapi.WriteError(w, 403)
		return uuid.Nil, false
	}
	svc := New(nil, allow, allow)

	// Invalid order id
	w := httptest.NewRecorder()
	r := httptest.NewRequest(http.MethodPost, "/captain/deliveries/0/cod-collect", bytes.NewBufferString(`{"requestId":"`+uuid.NewString()+`"}`))
	r.Header.Set("Content-Type", "application/json")
	svc.RecordCaptainCodCollection(w, r, 0)
	if w.Code != 400 {
		t.Fatalf("expected 400 for id=0, got %d", w.Code)
	}

	// Missing content-type
	w = httptest.NewRecorder()
	r = httptest.NewRequest(http.MethodPost, "/captain/deliveries/1/cod-collect", bytes.NewBufferString(`{"requestId":"`+uuid.NewString()+`"}`))
	svc.RecordCaptainCodCollection(w, r, 1)
	if w.Code != 400 {
		t.Fatalf("expected 400 for missing content-type, got %d", w.Code)
	}

	// Invalid UUID on operator handover
	w = httptest.NewRecorder()
	r = httptest.NewRequest(http.MethodPost, "/operator/cod-custody/1/handover", bytes.NewBufferString(`{"requestId":"bad"}`))
	r.Header.Set("Content-Type", "application/json")
	svc.SettleOperatorCodHandover(w, r, 1)
	if w.Code != 400 {
		t.Fatalf("expected 400 for bad requestId, got %d", w.Code)
	}

	// Forbidden operator guard
	deniedSvc := New(nil, deny, deny)
	w = httptest.NewRecorder()
	deniedSvc.ListOperatorCodCustody(w, httptest.NewRequest(http.MethodGet, "/operator/cod-custody", nil))
	if w.Code != 403 {
		t.Fatalf("expected 403 when operator guard denies, got %d", w.Code)
	}
}
