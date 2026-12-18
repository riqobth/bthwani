package discovery

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestSetOrderStoreRatingAcceptsOnlyCanonicalScores(t *testing.T) {
	d := Discovery{subject: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
		// Mark requests that passed input validation without reaching storage.
		w.WriteHeader(http.StatusUnauthorized)
		return uuid.Nil, false
	}}
	for _, tc := range []struct {
		score string
		want  int
	}{
		{"1", 401}, {"2", 401}, {"3", 401}, {"4", 401}, {"5", 401},
		{"0", 400}, {"6", 400}, {"-1", 400}, {"1.0", 400}, {"1e0", 400},
		{"2147483648", 400}, {"4294967297", 400}, {"9223372036854775808", 400},
		{`"1"`, 400}, {"null", 400},
	} {
		t.Run(tc.score, func(t *testing.T) {
			req := httptest.NewRequest(http.MethodPut, "/me/order-store-ratings/1", strings.NewReader(`{"score":`+tc.score+`}`))
			req.Header.Set("Content-Type", "application/json")
			w := httptest.NewRecorder()
			d.SetOrderStoreRating(w, req, 1)
			if w.Code != tc.want {
				t.Fatalf("score %s got HTTP %d, want %d", tc.score, w.Code, tc.want)
			}
		})
	}
}

type discoveryReadback struct {
	queries.DBTX
	json string
	err  error
}

func (r discoveryReadback) QueryRow(context.Context, string, ...any) pgx.Row { return r }
func (r discoveryReadback) Scan(dest ...any) error {
	if r.err != nil {
		return r.err
	}
	*(dest[0].(*[]byte)) = []byte(r.json)
	return nil
}

func TestStoreReviewReadbackFailsClosed(t *testing.T) {
	guard := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("10000000-0000-4000-8000-000000000001"), true
	}
	before := int64(11)
	for _, tc := range []struct {
		name, json string
		err        error
		want       int
		call       func(Discovery, http.ResponseWriter, *http.Request)
	}{
		{"owner sees unavailable as not found", "404", nil, 404, func(d Discovery, w http.ResponseWriter, r *http.Request) {
			d.GetCustomerStoreReview(w, r, 9)
		}},
		{"another order cannot be read through this review", `{"orderId":10,"state":"none","body":null}`, nil, 503, func(d Discovery, w http.ResponseWriter, r *http.Request) {
			d.GetCustomerStoreReview(w, r, 9)
		}},
		{"missing body in published review", `{"orderId":9,"state":"published","body":null}`, nil, 503, func(d Discovery, w http.ResponseWriter, r *http.Request) {
			d.GetCustomerStoreReview(w, r, 9)
		}},
		{"public page must not repeat the cursor", `{"items":[{"id":11,"score":4,"body":"Good","publishedAt":"2026-01-01T00:00:00Z"}],"more":false}`, nil, 503, func(d Discovery, w http.ResponseWriter, r *http.Request) {
			d.ListPublishedStoreReviews(w, r, 9, httpapi.ListPublishedStoreReviewsParams{Before: &before})
		}},
		{"operator queue returns only pending entries", `{"items":[{"id":10,"orderId":9,"storeId":2,"score":4,"state":"published","body":"Good","createdAt":"2026-01-01T00:00:00Z"}],"more":false}`, nil, 503, func(d Discovery, w http.ResponseWriter, r *http.Request) {
			d.ListOperatorStoreReviews(w, r, httpapi.ListOperatorStoreReviewsParams{})
		}},
		{"outage is not an empty review page", "", errors.New("fixture outage"), 503, func(d Discovery, w http.ResponseWriter, r *http.Request) {
			d.ListPublishedStoreReviews(w, r, 9, httpapi.ListPublishedStoreReviewsParams{})
		}},
		{"nonexistent public store ID rejected", "", nil, 400, func(d Discovery, w http.ResponseWriter, r *http.Request) {
			d.ListPublishedStoreReviews(w, r, 0, httpapi.ListPublishedStoreReviewsParams{})
		}},
		{"impossible totals are not published", `{"storeId":9,"count":2,"total":11}`, nil, 503, func(d Discovery, w http.ResponseWriter, r *http.Request) {
			d.GetPublishedStoreRating(w, r, 9)
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			d := Discovery{queries: queries.New(discoveryReadback{json: tc.json, err: tc.err}), subject: guard, operator: guard}
			w, r := httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, "/", nil)
			tc.call(d, w, r)
			if w.Code != tc.want || strings.Contains(w.Body.String(), "fixture outage") {
				t.Fatalf("status %d, want %d; body %q", w.Code, tc.want, w.Body.String())
			}
		})
	}
}
