package commerce

import (
	"net/http/httptest"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestCustodyReturnEvidence(t *testing.T) {
	req := &httpapi.StoreCustodyReturnReceipt{OrderId: 10, StoreId: 3, Revision: 4,
		RequestId: uuid.MustParse("00000000-0000-4000-8000-000000000001"),
		Action:    "request", ActorId: 9, Reason: "إرجاع", CreatedAt: time.Now()}
	conf := *req
	conf.Revision, conf.Action, conf.ActorId = 6, "confirm", 11
	conf.RequestId = uuid.MustParse("00000000-0000-4000-8000-000000000002")
	state := httpapi.StoreCustodyReturn{OrderId: 10, Revision: 7, State: "returned", Request: req, Confirmation: &conf}
	if !validCustodyReturn(state, 10, 3) || validCustodyReturn(state, 10, 4) || validCustodyReturn(state, 11, 3) {
		t.Fatal("custody scope validation failed")
	}
	conf.RequestId = req.RequestId
	if validCustodyReturn(state, 10, 3) {
		t.Fatal("duplicate request accepted")
	}
	conf.RequestId = uuid.New()
	conf.Revision = req.Revision
	if validCustodyReturn(state, 10, 3) {
		t.Fatal("out-of-order confirmation accepted")
	}
}

func TestSafetyDatabaseFenceIsConflict(t *testing.T) {
	w := httptest.NewRecorder()
	writeSafetyResult(w, nil, &pgconn.PgError{Code: "BS002"}, 0, func(int) bool { return true })
	if w.Code != 409 || w.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("unexpected response %d", w.Code)
	}
}
