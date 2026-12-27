package deliverystudy

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
)

type studyIdentity struct{}

func (studyIdentity) RequirePersonID(w http.ResponseWriter, r *http.Request) (int64, bool) {
	if r.Header.Get("X-Test-Role") == "" || r.Header.Get("X-Test-Role") == "unlinked" {
		w.WriteHeader(http.StatusForbidden)
		return 0, false
	}
	return 1, true
}

func (studyIdentity) RequireLinkedSubject(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	if r.Header.Get("X-Test-Role") == "" {
		w.WriteHeader(http.StatusUnauthorized)
		return uuid.Nil, false
	}
	return uuid.New(), true
}

func (studyIdentity) RequireOperator(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	if r.Header.Get("X-Test-Role") != "operator" {
		w.WriteHeader(http.StatusForbidden)
		return uuid.Nil, false
	}
	return uuid.New(), true
}

func studyRequest(mux *http.ServeMux, method, path, role, body string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, path, strings.NewReader(body))
	req.Header.Set("X-Test-Role", role)
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, req)
	return rec
}

func TestStudyAuthorizationAndInput(t *testing.T) {
	mux := http.NewServeMux()
	New().Register(mux, studyIdentity{})
	tests := []struct {
		method, path, role, body string
		status                   int
	}{
		{"GET", "/development/delivery-study", "", "", 401},
		{"GET", "/development/delivery-study", "merchant", "", 200},
		{"GET", "/development/delivery-study/operator", "customer", "", 403},
		{"PUT", "/development/delivery-study/operator/basic", "customer", "{}", 403},
		{"POST", "/development/delivery-study/subscription", "unlinked", "{}", 403},
		{"POST", "/development/delivery-study/cancel", "", "", 403},
		{"POST", "/development/delivery-study/subscription", "customer", `{"planId":"basic","revision":1,"consent":false}`, 400},
		{"POST", "/development/delivery-study/subscription", "customer", `{"planId":"basic","revision":1,"consent":true,"extra":1}`, 400},
		{"POST", "/development/delivery-study/subscription", "customer", `{"planId":"basic","revision":1,"consent":true}{}`, 400},
	}
	for _, tt := range tests {
		if got := studyRequest(mux, tt.method, tt.path, tt.role, tt.body).Code; got != tt.status {
			t.Errorf("%s %s as %s: status %d, want %d", tt.method, tt.path, tt.role, got, tt.status)
		}
	}
}

func TestStudyRevisionSnapshotAndCancellation(t *testing.T) {
	study := New()
	now := time.Date(2026, 1, 1, 12, 0, 0, 0, time.UTC)
	study.now = func() time.Time { return now }
	mux := http.NewServeMux()
	study.Register(mux, studyIdentity{})
	const subscribe = `{"planId":"basic","revision":1,"consent":true}`
	readSub := func(rec *httptest.ResponseRecorder) Subscription {
		t.Helper()
		if rec.Code != http.StatusOK {
			t.Fatalf("subscription status %d", rec.Code)
		}
		var sub Subscription
		if err := json.Unmarshal(rec.Body.Bytes(), &sub); err != nil {
			t.Fatal(err)
		}
		return sub
	}
	first := readSub(studyRequest(mux, "POST", "/development/delivery-study/subscription", "customer", subscribe))
	replay := readSub(studyRequest(mux, "POST", "/development/delivery-study/subscription", "customer", subscribe))
	if first != replay || first.Plan.Price != 1200 || !first.Ends.Equal(now.AddDate(0, 0, 30)) {
		t.Fatalf("replay changed accepted terms: %+v, %+v", first, replay)
	}
	update := `{"price":1500,"deliveries":5,"days":30,"minimum":100,"published":true,"revision":1}`
	if got := studyRequest(mux, "PUT", "/development/delivery-study/operator/basic", "operator", update).Code; got != 200 {
		t.Fatalf("update status %d", got)
	}
	if got := studyRequest(mux, "PUT", "/development/delivery-study/operator/basic", "operator", update).Code; got != 409 {
		t.Fatalf("stale update status %d", got)
	}
	readback := readSub(studyRequest(mux, "GET", "/development/delivery-study/subscription", "customer", ""))
	if readback.Plan != first.Plan {
		t.Fatalf("published changes altered accepted terms: %+v", readback.Plan)
	}
	cancelled := readSub(studyRequest(mux, "POST", "/development/delivery-study/cancel", "customer", ""))
	if !cancelled.Cancelled || !cancelled.Ends.Equal(first.Ends) {
		t.Fatalf("cancellation changed term: %+v", cancelled)
	}
	if got := studyRequest(mux, "POST", "/development/delivery-study/subscription", "customer", subscribe).Code; got != 409 {
		t.Fatalf("cancelled active subscription status %d", got)
	}
	now = first.Ends
	if got := strings.TrimSpace(studyRequest(mux, "GET", "/development/delivery-study/subscription", "customer", "").Body.String()); got != "null" {
		t.Fatalf("expired subscription: %s", got)
	}
}

func TestStudyConcurrentUpdatesKeepOneRevision(t *testing.T) {
	mux := http.NewServeMux()
	New().Register(mux, studyIdentity{})
	const count = 20
	statuses := make(chan int, count)
	var workers sync.WaitGroup
	for range count {
		workers.Add(1)
		go func() {
			defer workers.Done()
			statuses <- studyRequest(mux, "PUT", "/development/delivery-study/operator/basic", "operator",
				`{"price":1500,"deliveries":5,"days":30,"minimum":100,"published":true,"revision":1}`).Code
		}()
	}
	workers.Wait()
	close(statuses)
	success, conflict := 0, 0
	for status := range statuses {
		switch status {
		case 200:
			success++
		case 409:
			conflict++
		default:
			t.Fatalf("unexpected status %d", status)
		}
	}
	if success != 1 || conflict != count-1 {
		t.Fatalf("successes %d, conflicts %d", success, conflict)
	}
}
