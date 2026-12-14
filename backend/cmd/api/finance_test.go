package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDecodeFinanceInputs(t *testing.T) {
	validCredit := `{"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed","personId":1,"amountMinor":1000,"currency":"YER"}`
	gotCredit, ok := decodeCreditWallet(strings.NewReader(validCredit))
	if !ok || gotCredit.PersonId != 1 || gotCredit.AmountMinor != 1000 || gotCredit.Currency != "YER" {
		t.Fatalf("valid credit rejected: (%+v, %v)", gotCredit, ok)
	}
	for _, raw := range []string{
		`{}`,
		strings.Replace(validCredit, `"amountMinor":1000`, `"amountMinor":0`, 1),
		strings.Replace(validCredit, `"amountMinor":1000`, `"amountMinor":10.5`, 1),
		strings.Replace(validCredit, `"personId":1`, `"personId":0`, 1),
		strings.Replace(validCredit, `"currency":"YER"`, `"currency":"yer"`, 1),
		strings.Replace(validCredit, `"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed"`, `"requestId":"bad"`, 1),
	} {
		if _, ok := decodeCreditWallet(strings.NewReader(raw)); ok {
			t.Errorf("invalid credit accepted: %s", raw)
		}
	}

	if gotPay, ok := decodeOrderPay(strings.NewReader(`{"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed"}`)); !ok || gotPay.RequestId.String() != "50e74c88-456a-40cf-a116-36f96bea05ed" {
		t.Fatal("valid order pay rejected")
	}
	for _, raw := range []string{`{}`, `{"requestId":"bad"}`, `{"requestId":"50e74c88-456a-40cf-a116-36f96bea05ed","extra":"1"}`} {
		if _, ok := decodeOrderPay(strings.NewReader(raw)); ok {
			t.Errorf("invalid pay accepted: %s", raw)
		}
	}

	if bps, ok := decodeOrderSettle(strings.NewReader(`{"commissionBps":500}`)); !ok || bps != 500 {
		t.Fatal("valid settle rejected")
	}
	for _, raw := range []string{`{}`, `{"commissionBps":-1}`, `{"commissionBps":5001}`, `{"commissionBps":5.5}`, `{"commissionBps":"500"}`} {
		if _, ok := decodeOrderSettle(strings.NewReader(raw)); ok {
			t.Errorf("invalid settle accepted: %s", raw)
		}
	}
}

func TestFinanceBoundaryGuards(t *testing.T) {
	a := api{identityURL: "http://127.0.0.1:1", client: &http.Client{}}

	for _, tc := range []struct {
		name string
		call func(http.ResponseWriter, *http.Request)
		path string
	}{
		{"credit", a.CreditCustomerWallet, "/operator/wallets/credit"},
		{"ledger accounts", a.ListOperatorLedgerAccounts, "/operator/ledger/accounts"},
		{"ledger entries", a.ListOperatorLedgerEntries, "/operator/ledger/entries"},
		{"commissions", a.ListOperatorStoreCommissions, "/operator/commissions"},
		{"unsettled orders", a.ListUnsettledOrders, "/operator/orders/unsettled"},
		{"customer wallets", a.GetCustomerWallets, "/wallet"},
		{"merchant wallets", a.GetMerchantWallets, "/merchant/wallets"},
	} {
		w := httptest.NewRecorder()
		tc.call(w, httptest.NewRequest(http.MethodGet, tc.path, nil))
		assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
	}

	w := httptest.NewRecorder()
	a.PayCustomerOrder(w, httptest.NewRequest(http.MethodPost, "/orders/1/pay", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.RefundOrderHold(w, httptest.NewRequest(http.MethodPost, "/orders/1/refund", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.SettleStoreOrder(w, httptest.NewRequest(http.MethodPost, "/stores/1/orders/1/settle", nil), 1, 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.SetStoreCommission(w, httptest.NewRequest(http.MethodPut, "/operator/stores/1/commission", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.SettleOrderByPolicy(w, httptest.NewRequest(http.MethodPost, "/operator/orders/1/settle", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
}
