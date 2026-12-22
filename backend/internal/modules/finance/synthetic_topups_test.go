package finance

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestSyntheticProviderEvidence(t *testing.T) {
	const reference = "e1111111-1111-4111-8111-111111111111"
	const wallet = "e2222222-2222-4222-8222-222222222222"
	const valid = `{"provider":"synthetic-a","reference":"` + reference + `","walletReference":"` + wallet + `","status":"confirmed","currency":"YER","grossMinor":250,"feeMinor":10,"netMinor":240}`
	for _, tc := range []struct {
		name, body string
		code, want int
	}{
		{"valid", valid, 200, 200},
		{"missing fee", strings.Replace(valid, `,"feeMinor":10`, "", 1), 200, 503},
		{"wrong provider", strings.Replace(valid, "synthetic-a", "synthetic-b", 1), 200, 503},
		{"wrong reference", strings.Replace(valid, reference, wallet, 1), 200, 503},
		{"bad net", strings.Replace(valid, "240", "241", 1), 200, 503},
		{"duplicate", strings.Replace(valid, `"feeMinor":10`, `"feeMinor":10,"feeMinor":10`, 1), 200, 503},
		{"unknown field", strings.Replace(valid, `"feeMinor":10`, `"feeMinor":10,"extra":1`, 1), 200, 503},
		{"not found", "", 404, 404}, {"unavailable", "", 500, 503},
	} {
		t.Run(tc.name, func(t *testing.T) {
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.URL.Path != "/transfers/synthetic-a/"+reference || r.Header.Get("Authorization") != "Bearer secret" {
					t.Error("invalid provider request")
				}
				w.WriteHeader(tc.code)
				fmt.Fprint(w, tc.body)
			}))
			defer server.Close()
			a := Finance{}
			a.ConfigureSyntheticPaymentProvider(server.URL, "secret", server.Client())
			_, _, status := a.readSyntheticTransfer(context.Background(), "synthetic-a", uuid.MustParse(reference))
			if status != tc.want {
				t.Fatalf("got %d want %d", status, tc.want)
			}
		})
	}
	a := Finance{}
	if _, _, status := a.readSyntheticTransfer(context.Background(), "synthetic-a", uuid.MustParse(reference)); status != 503 {
		t.Fatal(status)
	}
}

func TestSyntheticReference(t *testing.T) {
	for _, tc := range []struct {
		provider, reference string
		valid               bool
	}{
		{"synthetic-a", "e1111111-1111-4111-8111-111111111111", true},
		{"other", "e1111111-1111-4111-8111-111111111111", false},
		{"synthetic-a", "00000000-0000-0000-0000-000000000000", false},
		{"synthetic-a", "bad", false},
	} {
		if _, ok := validSyntheticReference(tc.provider, tc.reference); ok != tc.valid {
			t.Errorf("%+v", tc)
		}
	}
}

func TestSyntheticProviderBProtocol(t *testing.T) {
	const ref = "e1111111-1111-4111-8111-111111111111"
	const wallet = "e2222222-2222-4222-8222-222222222222"
	const valid = `{"transactionId":"` + ref + `","walletId":"` + wallet + `","state":"settled","amount":{"currency":"YER","gross":250,"fee":10,"net":240}}`
	for _, tc := range []struct {
		body string
		want int
	}{
		{valid, 200}, {strings.Replace(valid, "settled", "unknown", 1), 503},
		{strings.Replace(valid, `"fee":10`, `"fee":10,"fee":10`, 1), 503},
		{strings.Replace(valid, `"fee":10`, `"fee":null`, 1), 503},
	} {
		server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/v2/transactions/"+ref {
				t.Error(r.URL.Path)
			}
			fmt.Fprint(w, tc.body)
		}))
		a := Finance{}
		a.ConfigureSyntheticPaymentProvider(server.URL, "secret", server.Client())
		result, _, status := a.readSyntheticTransfer(context.Background(), "synthetic-b", uuid.MustParse(ref))
		server.Close()
		if status != tc.want || (status == 200 && (result.Status != "confirmed" || result.NetMinor != 240)) {
			t.Fatalf("%+v: %d", result, status)
		}
	}
}
