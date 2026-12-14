package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDecodeCreateOrder(t *testing.T) {
	valid := `{"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed","storeId":10,"items":[{"itemId":1,"quantity":2},{"itemId":2,"quantity":3}]}`
	got, ids, qtys, ok := decodeCreateOrder(strings.NewReader(valid))
	if !ok || got.StoreId != 10 || len(ids) != 2 || ids[0] != 1 || qtys[1] != 3 {
		t.Fatalf("valid create order rejected: (%+v, %v, %v, %v)", got, ids, qtys, ok)
	}

	invalid := []string{
		`{}`,
		valid + `{}`,
		strings.Replace(valid, `"items":`, `"extra":1,"items":`, 1),
		strings.Replace(valid, `"storeId":10`, `"storeId":0`, 1),
		strings.Replace(valid, `"storeId":10`, `"storeId":10.5`, 1),
		strings.Replace(valid, `"items":[{"itemId":1,"quantity":2},{"itemId":2,"quantity":3}]`, `"items":[]`, 1),
		strings.Replace(valid, `"itemId":2`, `"itemId":1`, 1),
		strings.Replace(valid, `"quantity":2`, `"quantity":0`, 1),
		strings.Replace(valid, `"quantity":2`, `"quantity":-1`, 1),
		strings.Replace(valid, `"quantity":2`, `"quantity":1.5`, 1),
		strings.Replace(valid, `"quantity":2`, `"quantity":10001`, 1),
		strings.Replace(valid, `"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed"`, `"requestId":"bad"`, 1),
	}
	for _, raw := range invalid {
		if _, _, _, ok := decodeCreateOrder(strings.NewReader(raw)); ok {
			t.Errorf("invalid create order accepted: %s", raw)
		}
	}
}

func TestDecodeOrderCancelAndTransition(t *testing.T) {
	if rev, ok := decodeOrderCancel(strings.NewReader(`{"revision":"1"}`)); !ok || rev != 1 {
		t.Fatal("valid cancel payload rejected")
	}
	for _, raw := range []string{`{}`, `{"revision":"0"}`, `{"revision":"01"}`, `{"revision":"1","extra":"x"}`} {
		if _, ok := decodeOrderCancel(strings.NewReader(raw)); ok {
			t.Errorf("invalid cancel accepted: %s", raw)
		}
	}

	for _, action := range []string{"accept", "reject", "mark_ready", "complete", "authorize", "reoffer"} {
		raw := `{"action":"` + action + `","revision":"2"}`
		got, rev, ok := decodeOrderTransition(strings.NewReader(raw))
		if !ok || string(got) != action || rev != 2 {
			t.Fatalf("valid transition rejected: %s", raw)
		}
	}
	for _, raw := range []string{`{"action":"cancel","revision":"1"}`, `{"action":"accept","revision":"01"}`, `{"action":"accept","revision":"1","extra":"x"}`} {
		if _, _, ok := decodeOrderTransition(strings.NewReader(raw)); ok {
			t.Errorf("invalid transition accepted: %s", raw)
		}
	}
}

func TestOrderBoundaryGuards(t *testing.T) {
	a := api{identityURL: "http://127.0.0.1:1", client: &http.Client{}}

	w := httptest.NewRecorder()
	a.ListCustomerOrders(w, httptest.NewRequest(http.MethodGet, "/orders", nil))
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.CreateOrder(w, httptest.NewRequest(http.MethodPost, "/orders", nil))
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.GetCustomerOrder(w, httptest.NewRequest(http.MethodGet, "/orders/1", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.CancelCustomerOrder(w, httptest.NewRequest(http.MethodPost, "/orders/1/cancel", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.ListStoreOrders(w, httptest.NewRequest(http.MethodGet, "/stores/1/orders", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.TransitionStoreOrder(w, httptest.NewRequest(http.MethodPost, "/stores/1/orders/1/transition", nil), 1, 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
}

func TestDeliveryBoundary(t *testing.T) {
	a := api{}
	w := httptest.NewRecorder()
	a.ListCaptainTasks(w, httptest.NewRequest(http.MethodGet, "/orders/deliveries", nil))
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
	w = httptest.NewRecorder()
	a.TransitionDelivery(w, httptest.NewRequest(http.MethodPost, "/orders/1/delivery", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	for _, action := range []string{"request", "withdraw", "claim", "pickup", "receive"} {
		raw := `{"action":"` + action + `","revision":"3"}`
		got, rev, ok := httpapi.DecodeRevisionAction[httpapi.DeliveryInputAction](strings.NewReader(raw))
		if !ok || string(got) != action || rev != 3 {
			t.Errorf("invalid decoding for %s", action)
		}
		if _, _, ok := decodeOrderTransition(strings.NewReader(raw)); ok {
			t.Errorf("delivery action accepted on Store route: %s", action)
		}
	}
	for _, raw := range []string{`{"action":"authorize","revision":"3"}`, `{"action":"claim","revision":"03"}`, `{"action":"claim","revision":"3","captainId":"7"}`} {
		if _, _, ok := httpapi.DecodeRevisionAction[httpapi.DeliveryInputAction](strings.NewReader(raw)); ok {
			t.Errorf("accepted %s", raw)
		}
	}
}

func TestAvailabilityBoundary(t *testing.T) {
	a := api{}
	w := httptest.NewRecorder()
	a.GetCaptainAvailability(w, httptest.NewRequest(http.MethodGet, "/captain/availability", nil))
	assertRejection(t, w, 401, httpapi.Unauthorized)
	w = httptest.NewRecorder()
	a.SetCaptainAvailability(w, httptest.NewRequest(http.MethodPut, "/captain/availability", nil))
	assertRejection(t, w, 401, httpapi.Unauthorized)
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
