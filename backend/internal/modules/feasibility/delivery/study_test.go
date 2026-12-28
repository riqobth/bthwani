package delivery

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type testIdentity struct{}

func (testIdentity) RequirePersonID(w http.ResponseWriter, r *http.Request) (int64, bool) {
	switch r.Header.Get("X-Test-Role") {
	case "customer":
		return 1, true
	case "other":
		return 2, true
	default:
		w.WriteHeader(403)
		return 0, false
	}
}
func (testIdentity) RequireLinkedSubject(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	if r.Header.Get("X-Test-Role") == "" {
		w.WriteHeader(401)
		return uuid.Nil, false
	}
	return uuid.New(), true
}
func (testIdentity) RequireOperator(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	if r.Header.Get("X-Test-Role") != "operator" {
		w.WriteHeader(403)
		return uuid.Nil, false
	}
	return uuid.New(), true
}

func studyMux(s *Study) *http.ServeMux {
	m := http.NewServeMux()
	m.HandleFunc("GET /development/delivery-study", s.ListDeliveryStudyPlans)
	m.HandleFunc("GET /development/delivery-study/operator", s.ListOperatorDeliveryStudyPlans)
	m.HandleFunc("PUT /development/delivery-study/operator/{id}", func(w http.ResponseWriter, r *http.Request) {
		s.UpdateDeliveryStudyPlan(w, r, r.PathValue("id"))
	})
	m.HandleFunc("POST /development/delivery-study/operator/scenario", s.EvaluateDeliveryStudyScenario)
	m.HandleFunc("GET /development/delivery-study/subscription", s.GetDeliveryStudySubscription)
	m.HandleFunc("POST /development/delivery-study/subscription", s.StartDeliveryStudySubscription)
	m.HandleFunc("POST /development/delivery-study/cancel", s.CancelDeliveryStudySubscription)
	return m
}

func request(m http.Handler, method, path, role, body string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(method, path, strings.NewReader(body))
	r.Header.Set("X-Test-Role", role)
	r.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	m.ServeHTTP(w, r)
	return w
}

func TestStudyAuthorizationAndSharedTerms(t *testing.T) {
	s := New(testIdentity{})
	now := time.Date(2026, 1, 1, 12, 0, 0, 0, time.UTC)
	s.now = func() time.Time { return now }
	m := studyMux(s)
	const base = "/development/delivery-study"
	for _, tc := range []struct {
		method, path, role, body string
		status                   int
	}{
		{"GET", base, "", "", 401},
		{"GET", base + "/operator", "customer", "", 403},
		{"POST", base + "/operator/scenario", "customer", "{}", 403},
		{"POST", base + "/subscription", "customer", `{"planId":"basic","revision":1,"consent":false}`, 400},
		{"POST", base + "/subscription", "customer", `{"planId":"basic","revision":1,"consent":true,"extra":1}`, 400},
		{"GET", base + "/subscription", "customer", "", 404},
	} {
		if got := request(m, tc.method, tc.path, tc.role, tc.body).Code; got != tc.status {
			t.Errorf("%s %s: got %d want %d", tc.method, tc.path, got, tc.status)
		}
	}
	public := request(m, "GET", base, "merchant", "")
	if public.Code != 200 || strings.Contains(public.Body.String(), `"cost"`) || strings.Contains(public.Body.String(), `"fee"`) {
		t.Fatal("internal study costs were exposed")
	}
	const subscribe = `{"planId":"basic","revision":1,"consent":true}`
	first := request(m, "POST", base+"/subscription", "customer", subscribe)
	replay := request(m, "POST", base+"/subscription", "customer", subscribe)
	if first.Code != 200 || replay.Code != 200 || first.Body.String() != replay.Body.String() {
		t.Fatal("subscription replay changed the accepted terms")
	}
	if request(m, "GET", base+"/subscription", "other", "").Code != 404 {
		t.Fatal("another person could read the subscription")
	}
	update := `{"price":1500,"deliveries":5,"days":30,"minimum":100,"fee":400,"cost":250,"storeIds":["store-1"],"published":true,"revision":1}`
	if request(m, "PUT", base+"/operator/basic", "customer", update).Code != 403 ||
		request(m, "PUT", base+"/operator/basic", "operator", update).Code != 200 ||
		request(m, "PUT", base+"/operator/basic", "operator", update).Code != 409 {
		t.Fatal("update authorization or revision check failed")
	}
	var before, after httpapi.DeliveryStudySubscription
	if json.Unmarshal(first.Body.Bytes(), &before) != nil ||
		json.Unmarshal(request(m, "GET", base+"/subscription", "customer", "").Body.Bytes(), &after) != nil ||
		before.Plan.Price != 1200 || after.Plan.Price != 1200 || after.Plan.Revision != 1 {
		t.Fatal("published changes altered the accepted subscription")
	}
	if request(m, "POST", base+"/cancel", "customer", "").Code != 200 ||
		request(m, "POST", base+"/subscription", "customer", subscribe).Code != 409 {
		t.Fatal("cancellation did not retain the current term")
	}
	now = before.Ends
	if request(m, "GET", base+"/subscription", "customer", "").Code != 404 {
		t.Fatal("expired subscription remained active")
	}
}

func TestStudyScenarioUsesSharedLifecycle(t *testing.T) {
	m := studyMux(New(testIdentity{}))
	const path = "/development/delivery-study/operator/scenario"
	const scenario = `{"planId":"basic","revision":1,"used":7,"actions":[
		{"kind":"start","day":0,"consent":true,"renewalConsent":true},
		{"kind":"use","day":1,"orderId":"order-1","storeId":"store-1","subtotal":500,"eligible":true},
		{"kind":"use","day":1,"orderId":"order-1","storeId":"store-1","subtotal":500,"eligible":true},
		{"kind":"renew","day":30,"consent":true}]}`
	w := request(m, "POST", path, "operator", scenario)
	var result httpapi.DeliveryStudyScenarioResult
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &result) != nil || result.Estimate.Covered != 4 ||
		result.Estimate.Savings != 400 || result.Estimate.Margin != 200 || result.Estimate.BreakEven == nil ||
		*result.Estimate.BreakEven != 3 || result.Subscription == nil || result.Subscription.StartsDay != 30 ||
		result.Subscription.EndsDay != 60 || len(result.Subscription.Orders) != 0 {
		t.Fatalf("unexpected scenario: %d %s", w.Code, w.Body.String())
	}
	for _, body := range []string{
		`{"planId":"basic","revision":2,"used":0,"actions":[]}`,
		`{"planId":"basic","revision":1,"used":0,"actions":[{"kind":"start","day":0,"consent":false}]}`,
		`{"planId":"basic","revision":1,"used":0,"actions":[{"kind":"start","day":0,"consent":true},{"kind":"use","day":1,"orderId":"order-1","storeId":"elsewhere","subtotal":500,"eligible":true}]}`,
		`{"planId":"basic","revision":1,"used":0,"actions":[{"kind":"start","day":0,"consent":true,"renewalConsent":true},{"kind":"cancel","day":1},{"kind":"renew","day":30,"consent":true}]}`,
	} {
		if got := request(m, "POST", path, "operator", body).Code; got != 409 {
			t.Errorf("expected conflict, got %d for %s", got, body)
		}
	}
}

func TestStudyConcurrentPlanUpdates(t *testing.T) {
	m := studyMux(New(testIdentity{}))
	const update = `{"price":1500,"deliveries":5,"days":30,"minimum":100,"fee":400,"cost":250,"storeIds":["store-1"],"published":true,"revision":1}`
	const count = 20
	statuses := make(chan int, count)
	var workers sync.WaitGroup
	for range count {
		workers.Add(1)
		go func() {
			defer workers.Done()
			statuses <- request(m, "PUT", "/development/delivery-study/operator/basic", "operator", update).Code
		}()
	}
	workers.Wait()
	close(statuses)
	success := 0
	for status := range statuses {
		if status == 200 {
			success++
		} else if status != 409 {
			t.Fatalf("unexpected status %d", status)
		}
	}
	if success != 1 {
		t.Fatalf("got %d successful updates", success)
	}
}
