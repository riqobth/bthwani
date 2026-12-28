package geography

import (
	"math"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestGeofenceValidation(t *testing.T) {
	op := uuid.New()
	handler := Geography{
		requireOperator: func(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
			return op, true
		},
	}

	t.Run("resolve rejects invalid coordinates", func(t *testing.T) {
		for _, p := range []httpapi.ResolveDeliveryZoneParams{
			{Lat: 91, Lng: 44},
			{Lat: 15, Lng: -181},
			{Lat: math.NaN(), Lng: 44},
		} {
			rec := httptest.NewRecorder()
			req := httptest.NewRequest(http.MethodGet, "/service-areas/resolve-zone", nil)
			handler.ResolveDeliveryZone(rec, req, p)
			if rec.Code != 400 {
				t.Fatalf("expected 400 for %+v, got %d", p, rec.Code)
			}
		}
	})

	t.Run("set rejects non-operator", func(t *testing.T) {
		denied := Geography{
			requireOperator: func(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
				httpapi.WriteError(w, 403)
				return uuid.Nil, false
			},
		}
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPut, "/operator/service-areas/1/geofence", strings.NewReader(`{"geometryKind":"circle","centerLat":15.3,"centerLng":44.2,"radiusMeters":1000,"baseFeeMinor":500,"currency":"YER"}`))
		req.Header.Set("Content-Type", "application/json")
		denied.SetServiceAreaGeofence(rec, req, 1)
		if rec.Code != 403 {
			t.Fatalf("expected 403, got %d", rec.Code)
		}
	})

	cases := []struct {
		name string
		id   int64
		body string
	}{
		{"invalid id", 0, `{"geometryKind":"circle","centerLat":15.3,"centerLng":44.2,"radiusMeters":1000,"baseFeeMinor":500,"currency":"YER"}`},
		{"circle too small radius", 1, `{"geometryKind":"circle","centerLat":15.3,"centerLng":44.2,"radiusMeters":10,"baseFeeMinor":500,"currency":"YER"}`},
		{"circle with polygonPoints", 1, `{"geometryKind":"circle","centerLat":15.3,"centerLng":44.2,"radiusMeters":1000,"polygonPoints":[],"baseFeeMinor":500,"currency":"YER"}`},
		{"polygon too few vertices", 1, `{"geometryKind":"polygon","polygonPoints":[{"lat":15.3,"lng":44.2},{"lat":15.4,"lng":44.3}],"baseFeeMinor":500,"currency":"YER"}`},
		{"polygon duplicate vertices", 1, `{"geometryKind":"polygon","polygonPoints":[{"lat":15.3,"lng":44.2},{"lat":15.3,"lng":44.2},{"lat":15.4,"lng":44.3}],"baseFeeMinor":500,"currency":"YER"}`},
		{"polygon with centerLat", 1, `{"geometryKind":"polygon","centerLat":15.3,"polygonPoints":[{"lat":15.3,"lng":44.2},{"lat":15.3,"lng":44.3},{"lat":15.4,"lng":44.3}],"baseFeeMinor":500,"currency":"YER"}`},
		{"invalid currency", 1, `{"geometryKind":"circle","centerLat":15.3,"centerLng":44.2,"radiusMeters":1000,"baseFeeMinor":500,"currency":"ye"}`},
		{"negative fee", 1, `{"geometryKind":"circle","centerLat":15.3,"centerLng":44.2,"radiusMeters":1000,"baseFeeMinor":-1,"currency":"YER"}`},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			req := httptest.NewRequest(http.MethodPut, "/operator/service-areas/1/geofence", strings.NewReader(tc.body))
			req.Header.Set("Content-Type", "application/json")
			handler.SetServiceAreaGeofence(rec, req, tc.id)
			if rec.Code != 400 {
				t.Fatalf("expected 400 for %s, got %d", tc.name, rec.Code)
			}
		})
	}
}
