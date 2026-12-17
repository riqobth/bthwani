package main

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestOrderBoundaryGuards(t *testing.T) {
	a := newAPI(nil, "http://127.0.0.1:1", &http.Client{})

	w := httptest.NewRecorder()
	a.ListCustomerOrders(w, httptest.NewRequest(http.MethodGet, "/orders", nil))
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.CreateOrder(w, httptest.NewRequest(http.MethodPost, "/orders", nil))
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.GetCustomerOrder(w, httptest.NewRequest(http.MethodGet, "/orders/1", nil), 1, httpapi.GetCustomerOrderParams{})
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.GetCustomerOrderRequest(w, httptest.NewRequest(http.MethodGet, "/orders/requests/00000000-0000-0000-0000-000000000000", nil), uuid.Nil)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.GetCheckoutAttempt(w, httptest.NewRequest(http.MethodGet, "/orders/checkout-attempt", nil), httpapi.GetCheckoutAttemptParams{})
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
	w = httptest.NewRecorder()
	a.SaveCheckoutAttempt(w, httptest.NewRequest(http.MethodPut, "/orders/checkout-attempt", nil))
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
	w = httptest.NewRecorder()
	a.CloseCheckoutAttempt(w, httptest.NewRequest(http.MethodPost, "/orders/checkout-attempt/00000000-0000-0000-0000-000000000000/close", nil), uuid.Nil)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.CancelCustomerOrder(w, httptest.NewRequest(http.MethodPost, "/orders/1/cancel", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.ListStoreOrders(w, httptest.NewRequest(http.MethodGet, "/stores/1/orders", nil), 1, httpapi.ListStoreOrdersParams{})
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.TransitionStoreOrder(w, httptest.NewRequest(http.MethodPost, "/stores/1/orders/1/transition", nil), 1, 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
}

func TestDeliveryBoundary(t *testing.T) {
	a := newAPI(nil, "", nil)
	w := httptest.NewRecorder()
	a.ListCaptainTasks(w, httptest.NewRequest(http.MethodGet, "/orders/deliveries", nil), httpapi.ListCaptainTasksParams{})
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
	w = httptest.NewRecorder()
	a.TransitionDelivery(w, httptest.NewRequest(http.MethodPost, "/orders/1/delivery", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

}

func TestAvailabilityBoundary(t *testing.T) {
	a := newAPI(nil, "", nil)
	w := httptest.NewRecorder()
	a.GetCaptainAvailability(w, httptest.NewRequest(http.MethodGet, "/captain/availability", nil))
	assertRejection(t, w, 401, httpapi.Unauthorized)
	w = httptest.NewRecorder()
	a.SetCaptainAvailability(w, httptest.NewRequest(http.MethodPut, "/captain/availability", nil))
	assertRejection(t, w, 401, httpapi.Unauthorized)
}

func TestCheckoutJourneyRouteRequiresLinkedCustomer(t *testing.T) {
	routes := httpapi.Handler(newAPI(nil, "http://127.0.0.1:1", &http.Client{}))
	for _, target := range []struct{ method, url string }{
		{http.MethodGet, "/orders/checkout-journey"},
		{http.MethodGet, "/orders/checkout-journeys"},
		{http.MethodPut, "/orders/checkout-journey?journeyId=82010000-0000-4000-8000-000000000098"},
	} {
		t.Run(target.method, func(t *testing.T) {
			w := httptest.NewRecorder()
			routes.ServeHTTP(w, httptest.NewRequest(target.method, target.url, nil))
			assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
		})
	}
}

func TestDeliveryAcceptsDeclineAsAnExplicitCommand(t *testing.T) {
	if !httpapi.DeliveryInputAction("decline").Valid() {
		t.Fatal("pre-custody decline is not admitted by the delivery contract")
	}
}
