package commerce

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestPagedOrdersFailClosedWithoutPartialReads(t *testing.T) {
	subject := uuid.MustParse("a1111111-1111-4111-8111-111111111111")
	for _, scope := range []string{"customer", "merchant"} {
		t.Run(scope, func(t *testing.T) {
			serve := func(a Commerce, w http.ResponseWriter, r *http.Request) {
				if scope == "customer" {
					a.ListCustomerOrderPage(w, r, httpapi.ListCustomerOrderPageParams{State: "active"})
					return
				}
				a.ListStoreOrderPage(w, r, 37, httpapi.ListStoreOrderPageParams{State: "active"})
			}
			owner := func(_ context.Context, s uuid.UUID, id int64) (bool, error) {
				if s != subject || id != 37 {
					t.Fatal("mis-scoped Store ownership read")
				}
				return true, nil
			}
			api := Commerce{
				requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return subject, true },
				ownsStore:            owner,
				queries:              commercequeries.New(failedOrderProjection{err: errors.New("private database diagnostic")}),
			}
			for _, tc := range []struct {
				url  string
				want int
			}{
				{"/?state=active&before=", 400},
				{"/?state=active&state=past", 400},
				{"/?state=active", 503},
			} {
				w := httptest.NewRecorder()
				serve(api, w, httptest.NewRequest(http.MethodGet, tc.url, nil))
				if w.Code != tc.want || strings.Contains(w.Body.String(), "private") || strings.Contains(w.Body.String(), "items") {
					t.Fatalf("protected order page returned %d for %s", w.Code, tc.url)
				}
			}
			if scope == "merchant" {
				api.ownsStore = func(context.Context, uuid.UUID, int64) (bool, error) {
					return false, errors.New("unavailable authority")
				}
				w := httptest.NewRecorder()
				serve(api, w, httptest.NewRequest(http.MethodGet, "/?state=active", nil))
				if w.Code != 503 || strings.Contains(w.Body.String(), "authority") {
					t.Fatal("failed ownership check did not fail closed")
				}
			}
		})
	}
}

func TestOrderPageDropsOnlyTheExtraOlderRow(t *testing.T) {
	orders := make([]httpapi.Order, 21)
	for i := range orders {
		orders[i].Id = int64(i + 100)
	}
	w := httptest.NewRecorder()
	writeOrderPage(w, orders)
	var page httpapi.OrderPage
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &page) != nil || !page.More || len(page.Items) != 20 {
		t.Fatal("wrong page envelope", w.Body.String())
	}
	for i, row := range page.Items {
		if row.Id != int64(120-i) {
			t.Fatalf("row %d has unexpected ID %d", i, row.Id)
		}
	}
}
