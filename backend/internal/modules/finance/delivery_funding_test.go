package finance

import (
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDeliveryFundingViewValidation(t *testing.T) {
	const version = "00000000-0000-4000-8000-000000000001"
	const row = `{"versionId":"` + version + `","previousVersion":null,"sponsor":"platform","scope":"synthetic_threshold_exemption","consented":true,"activated":true}`
	const view = `{"storeId":1,"currency":"USD","currentVersion":"` + version + `","versions":[` + row + `]}`
	cases := []struct {
		name, raw string
		err       error
		status    int
	}{
		{"valid", view, nil, 200},
		{"empty", `{"storeId":1,"currency":"USD","currentVersion":null,"versions":[]}`, nil, 200},
		{"unauthorized", "404", nil, 404},
		{"conflict", "409", nil, 409},
		{"database error", "", errors.New("unavailable"), 503},
		{"wrong store", strings.Replace(view, `"storeId":1`, `"storeId":2`, 1), nil, 503},
		{"wrong currency", strings.Replace(view, "USD", "EUR", 1), nil, 503},
		{"missing current", `{"storeId":1,"currency":"USD","versions":[]}`, nil, 503},
		{"null versions", `{"storeId":1,"currency":"USD","currentVersion":null,"versions":null}`, nil, 503},
		{"duplicate version", strings.Replace(view, row, row+","+row, 1), nil, 503},
		{"missing flag", strings.Replace(view, `,"activated":true`, "", 1), nil, 503},
		{"null flag", strings.Replace(view, `"activated":true`, `"activated":null`, 1), nil, 503},
		{"activation without consent", strings.Replace(view, `"consented":true`, `"consented":false`, 1), nil, 503},
		{"wrong scope", strings.Replace(view, "synthetic_threshold_exemption", "production", 1), nil, 503},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			decodeDeliveryFundingView(rec, []byte(tc.raw), tc.err, 1, "USD")
			if rec.Code != tc.status || rec.Header().Get("Cache-Control") != "no-store" {
				t.Fatalf("got status %d and cache %q", rec.Code, rec.Header().Get("Cache-Control"))
			}
		})
	}
}

func TestDeliveryFundingCurrencyQuery(t *testing.T) {
	for _, tc := range []struct {
		query string
		valid bool
	}{
		{"currency=USD", true}, {"", false}, {"currency=usd", false},
		{"currency=USD&currency=USD", false}, {"currency=USD&extra=x", false},
	} {
		r := httptest.NewRequest(http.MethodGet, "/?"+tc.query, nil)
		if _, valid := deliveryFundingCurrency(r.URL.Query()); valid != tc.valid {
			t.Errorf("%q: got %v", tc.query, valid)
		}
	}
}

func TestDeliveryFundingProposalRejectsInvalidRequests(t *testing.T) {
	subject := uuid.New()
	handler := Finance{requireOperator: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return subject, true
	}}
	const request = "00000000-0000-4000-8000-000000000001"
	for _, body := range []string{
		`{}`,
		`{"requestId":"` + request + `","currency":"usd","previousVersionId":null,"sponsor":"platform"}`,
		`{"requestId":"` + request + `","currency":"USD","sponsor":"platform"}`,
		`{"requestId":"` + request + `","currency":"USD","previousVersionId":"invalid","sponsor":"platform"}`,
		`{"requestId":"` + request + `","currency":"USD","previousVersionId":null,"sponsor":"customer"}`,
		`{"requestId":"` + request + `","currency":"USD","previousVersionId":null,"sponsor":"store","sponsor":"platform"}`,
		`{"requestId":"` + request + `","currency":"USD","previousVersionId":null,"sponsor":"store","extra":true}`,
	} {
		rec := httptest.NewRecorder()
		r := httptest.NewRequest(http.MethodPost, "/operator/stores/1/delivery-funding", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		handler.ProposeOperatorStoreDeliveryFunding(rec, r, 1)
		if rec.Code != 400 {
			t.Errorf("%s: got %d", body, rec.Code)
		}
	}
}

func TestDeliveryFundingReceiptValidation(t *testing.T) {
	id := uuid.New()
	for _, tc := range []struct {
		raw    string
		status int
	}{
		{`{"versionId":"` + id.String() + `"}`, 200},
		{`{"versionId":"00000000-0000-0000-0000-000000000000"}`, 503},
		{`{"versionId":"` + uuid.NewString() + `"}`, 503},
		{"409", 409},
	} {
		rec := httptest.NewRecorder()
		writeDeliveryFundingReceipt(rec, []byte(tc.raw), nil, "versionId", id)
		if rec.Code != tc.status {
			t.Errorf("%s: got %d", tc.raw, rec.Code)
		}
	}
}

func TestDeliveryFundingAuthorizationPrecedesValidation(t *testing.T) {
	handler := Finance{requireOperator: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
		httpapi.WriteError(w, 403)
		return uuid.Nil, false
	}}
	rec := httptest.NewRecorder()
	handler.ProposeOperatorStoreDeliveryFunding(rec, httptest.NewRequest(http.MethodPost, "/", nil), 0)
	if rec.Code != 403 {
		t.Fatalf("got %d", rec.Code)
	}
}
