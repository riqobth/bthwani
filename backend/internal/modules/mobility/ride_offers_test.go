package mobility

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/mobility/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type autoFareQuerySpy struct {
	queries.DBTX
	ceiling pgtype.Int8
	calls   int
}

func (s *autoFareQuerySpy) QueryRow(_ context.Context, _ string, args ...any) pgx.Row {
	s.calls++
	s.ceiling = args[3].(pgtype.Int8)
	return autoFareRow{}
}

type autoFareRow struct{}

func (autoFareRow) Scan(dest ...any) error {
	*dest[0].(*[]byte) = []byte(`{"revision":2,"autoCeilingMinor":null,"offers":[]}`)
	return nil
}

func TestDisableAutomaticFareAcceptsExplicitNull(t *testing.T) {
	db := &autoFareQuerySpy{}
	app := Mobility{queries: queries.New(db), requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("11111111-1111-4111-8111-111111111111"), true
	}}
	for _, tc := range []struct {
		body   string
		status int
	}{
		{`{"revision":1,"ceilingMinor":null}`, 200},
		{`{"revision":null,"ceilingMinor":null}`, 400},
		{`{"revision":1}`, 400},
	} {
		r := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tc.body))
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		app.SetCustomerRideAutoFare(w, r, 1)
		if w.Code != tc.status {
			t.Fatalf("status %d, want %d", w.Code, tc.status)
		}
	}
	if db.calls != 1 || db.ceiling.Valid {
		t.Fatal("explicit null did not reach the owning operation")
	}
}

func TestCustomerOfferBasisValidation(t *testing.T) {
	offer := httpapi.RideFareOffer{Id: 2, RideId: 1, CaptainId: 3, AmountMinor: 30000,
		CeilingMinor: 160000, Currency: "YER", ExpiresAt: time.Now()}
	estimate := httpapi.RideFareEstimate{VehicleClass: "economy", Currency: "YER", IsEstimate: true,
		BaseFareMinor: 50000, PerKmRateMinor: 25000, DistanceFareMinor: 30000,
		MinimumFareMinor: 80000, EstimatedTotalMinor: 80000, BasisSummary: "basis", Disclaimer: "estimate"}
	minimum, invalid := int64(80000), int64(1)
	page := func(entry httpapi.CustomerRideOfferWithBasis) httpapi.CustomerRideOffersWithBasis {
		return httpapi.CustomerRideOffersWithBasis{Revision: 1, Offers: []httpapi.CustomerRideOfferWithBasis{entry}}
	}
	for _, entry := range []httpapi.CustomerRideOfferWithBasis{
		{Offer: offer, Estimate: &estimate}, {Offer: offer, MinimumFareMinor: &minimum}, {Offer: offer},
	} {
		if !validCustomerRideOffersWithBasis(page(entry), 1) {
			t.Fatal("valid basis rejected")
		}
	}
	for _, entry := range []httpapi.CustomerRideOfferWithBasis{
		{Offer: offer, Estimate: &estimate, MinimumFareMinor: &minimum}, {Offer: offer, MinimumFareMinor: &invalid},
	} {
		if validCustomerRideOffersWithBasis(page(entry), 1) {
			t.Fatal("invalid basis accepted")
		}
	}
}

func TestCustomerOfferBasisRejectsUnexpectedQuery(t *testing.T) {
	module := Mobility{requireLinkedSubject: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("11111111-1111-4111-8111-111111111111"), true
	}}
	w := httptest.NewRecorder()
	module.ListCustomerRideOffersWithBasis(w, httptest.NewRequest(http.MethodGet, "/?includePrivate=true", nil), 1)
	if w.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want 400", w.Code)
	}
}
