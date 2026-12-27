package main

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/google/uuid"
)

type studyTestIdentity struct {
	allowed, operator bool
	person            int64
}

func (i studyTestIdentity) RequirePersonID(w http.ResponseWriter, r *http.Request) (int64, bool) {
	if !i.allowed {
		w.WriteHeader(401)
		return 0, false
	}
	return i.person, true
}
func (i studyTestIdentity) RequireLinkedSubject(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	if !i.allowed {
		w.WriteHeader(401)
		return uuid.Nil, false
	}
	return uuid.New(), true
}
func (i studyTestIdentity) RequireOperator(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	if !i.allowed || !i.operator {
		w.WriteHeader(403)
		return uuid.Nil, false
	}
	return uuid.New(), true
}
func TestDeliveryStudyLifecycle(t *testing.T) {
	s := newDeliveryStudy()
	now := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	s.now = func() time.Time { return now }
	call := func(id studyTestIdentity, method, path, body string, want int) string {
		t.Helper()
		mux := http.NewServeMux()
		s.register(mux, id)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, httptest.NewRequest(method, "/development/delivery-study"+path, bytes.NewBufferString(body)))
		if w.Code != want {
			t.Fatalf("%s %s: got %d %s, want %d", method, path, w.Code, w.Body.String(), want)
		}
		return w.Body.String()
	}
	customer := studyTestIdentity{allowed: true, person: 1}
	operator := studyTestIdentity{allowed: true, operator: true, person: 2}
	call(studyTestIdentity{}, "GET", "", "", 401)
	call(customer, "PUT", "/operator/basic", `{"price":1}`, 403)
	call(customer, "GET", "", "", 200)
	call(customer, "POST", "/subscription", `{"planId":"basic","revision":1,"consent":false}`, 400)
	body := `{"planId":"basic","revision":1,"consent":true}`
	first := call(customer, "POST", "/subscription", body, 200)
	if again := call(customer, "POST", "/subscription", body, 200); again != first {
		t.Fatal("retry changed subscription")
	}
	call(customer, "POST", "/subscription", `{"planId":"gold","revision":1,"consent":true}`, 409)
	call(studyTestIdentity{allowed: true, person: 3}, "GET", "/subscription", "", 200)
	call(customer, "POST", "/cancel", "", 200)
	call(operator, "PUT", "/operator/basic", `{"price":900,"deliveries":5,"days":30,"minimum":0,"published":true,"revision":1}`, 200)
	call(operator, "PUT", "/operator/basic", `{"price":800,"deliveries":5,"days":30,"minimum":0,"published":true,"revision":1}`, 409)
	now = now.AddDate(0, 0, 31)
	call(customer, "GET", "/subscription", "", 200)
	call(customer, "POST", "/subscription", body, 409)
	call(customer, "POST", "/subscription", `{"planId":"basic","revision":2,"consent":true}`, 200)
	call(operator, "PUT", "/operator/basic", `{"price":900,"deliveries":5,"days":30,"minimum":0,"published":false,"revision":2}`, 200)
	call(studyTestIdentity{allowed: true, person: 4}, "POST", "/subscription", `{"planId":"basic","revision":3,"consent":true}`, 404)
	call(operator, "PUT", "/operator/basic", `{"price":900,"deliveries":0,"days":30,"minimum":0,"published":true,"revision":3}`, 400)
}

func TestDeliveryStudyConcurrentConsent(t *testing.T) {
	study := newDeliveryStudy()
	mux := http.NewServeMux()
	study.register(mux, studyTestIdentity{allowed: true, person: 1})
	results := make(chan int, 32)
	for i := 0; i < cap(results); i++ {
		go func() {
			w := httptest.NewRecorder()
			r := httptest.NewRequest("POST", "/development/delivery-study/subscription", bytes.NewBufferString(`{"planId":"basic","revision":1,"consent":true}`))
			mux.ServeHTTP(w, r)
			results <- w.Code
		}()
	}
	for i := 0; i < cap(results); i++ {
		if status := <-results; status != 200 {
			t.Fatalf("concurrent retry returned %d", status)
		}
	}
	study.mu.Lock()
	defer study.mu.Unlock()
	if len(study.subscriptions) != 1 {
		t.Fatalf("got %d subscriptions", len(study.subscriptions))
	}
}
