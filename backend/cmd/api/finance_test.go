package main

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestFinanceBoundaryGuards(t *testing.T) {
	a := newAPI(nil, "http://127.0.0.1:1", &http.Client{})

	for _, tc := range []struct {
		name string
		call func(http.ResponseWriter, *http.Request)
		path string
	}{
		{"credit", a.ReconcileSyntheticTopup, "/operator/wallets/reconcile"},
		{"request wallet change", a.RequestSyntheticWalletChange, "/me/wallet-changes"},
		{"review queue", a.ListOperatorSyntheticWalletChanges, "/operator/wallet-changes"},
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
