package geography

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"reflect"
	"testing"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/riqobth/bthwani/backend/internal/modules/geography/internal/queries"
)

type deliveryFeeDB struct {
	raw string
	err error
}

func (db deliveryFeeDB) Exec(context.Context, string, ...interface{}) (pgconn.CommandTag, error) {
	panic("unexpected Exec")
}

func (db deliveryFeeDB) Query(context.Context, string, ...interface{}) (pgx.Rows, error) {
	panic("unexpected Query")
}

func (db deliveryFeeDB) QueryRow(context.Context, string, ...interface{}) pgx.Row {
	return db
}

func (db deliveryFeeDB) Scan(dest ...interface{}) error {
	if db.err != nil {
		return db.err
	}
	*dest[0].(*[]byte) = []byte(db.raw)
	return nil
}

func TestPublicDeliveryBaseFee(t *testing.T) {
	cases := []struct {
		name, path, raw string
		id              int64
		dbErr           error
		status          int
	}{
		{"invalid id", "/service-areas/0/delivery-base-fee", "", 0, nil, 400},
		{"unsafe id", "/service-areas/1/delivery-base-fee", "", 9007199254740992, nil, 400},
		{"query rejected", "/service-areas/1/delivery-base-fee?extra=1", "", 1, nil, 400},
		{"database unavailable", "/service-areas/1/delivery-base-fee", "", 1, errors.New("database unavailable"), 503},
		{"inactive area", "/service-areas/1/delivery-base-fee", "404", 1, nil, 404},
		{"unconfigured", "/service-areas/1/delivery-base-fee", `{"serviceAreaId":1,"baseFeeMinor":null,"currency":null,"revision":null}`, 1, nil, 200},
		{"zero", "/service-areas/1/delivery-base-fee", `{"serviceAreaId":1,"baseFeeMinor":0,"currency":"YER","revision":"1"}`, 1, nil, 200},
		{"positive", "/service-areas/1/delivery-base-fee", `{"serviceAreaId":1,"baseFeeMinor":500,"currency":"YER","revision":"2"}`, 1, nil, 200},
		{"invalid JSON", "/service-areas/1/delivery-base-fee", "{", 1, nil, 503},
		{"missing field", "/service-areas/1/delivery-base-fee", `{"serviceAreaId":1,"baseFeeMinor":null,"currency":null}`, 1, nil, 503},
		{"extra field", "/service-areas/1/delivery-base-fee", `{"serviceAreaId":1,"baseFeeMinor":null,"currency":null,"revision":null,"extra":true}`, 1, nil, 503},
		{"wrong area", "/service-areas/1/delivery-base-fee", `{"serviceAreaId":2,"baseFeeMinor":null,"currency":null,"revision":null}`, 1, nil, 503},
		{"inconsistent nulls", "/service-areas/1/delivery-base-fee", `{"serviceAreaId":1,"baseFeeMinor":null,"currency":"YER","revision":null}`, 1, nil, 503},
		{"negative fee", "/service-areas/1/delivery-base-fee", `{"serviceAreaId":1,"baseFeeMinor":-1,"currency":"YER","revision":"1"}`, 1, nil, 503},
		{"unsafe fee", "/service-areas/1/delivery-base-fee", `{"serviceAreaId":1,"baseFeeMinor":9007199254740992,"currency":"YER","revision":"1"}`, 1, nil, 503},
		{"invalid currency", "/service-areas/1/delivery-base-fee", `{"serviceAreaId":1,"baseFeeMinor":1,"currency":"yer","revision":"1"}`, 1, nil, 503},
		{"invalid revision", "/service-areas/1/delivery-base-fee", `{"serviceAreaId":1,"baseFeeMinor":1,"currency":"YER","revision":"01"}`, 1, nil, 503},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			handler := Geography{queries: queries.New(deliveryFeeDB{raw: tc.raw, err: tc.dbErr})}
			rec := httptest.NewRecorder()
			handler.GetPublicDeliveryBaseFee(rec, httptest.NewRequest(http.MethodGet, tc.path, nil), tc.id)
			if rec.Code != tc.status || rec.Header().Get("Cache-Control") != "no-store" {
				t.Fatalf("got status %d and cache %q", rec.Code, rec.Header().Get("Cache-Control"))
			}
			if tc.status == http.StatusOK {
				var got, want any
				if json.Unmarshal(rec.Body.Bytes(), &got) != nil || json.Unmarshal([]byte(tc.raw), &want) != nil || !reflect.DeepEqual(got, want) {
					t.Fatalf("unexpected response: %s", rec.Body.String())
				}
			}
		})
	}
}
