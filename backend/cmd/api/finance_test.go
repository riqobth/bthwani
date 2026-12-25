package main

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"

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
		{"request Merchant payout", a.RequestMerchantSyntheticPayout, "/merchant/payouts"},
		{"Merchant payouts", a.ListMerchantSyntheticPayouts, "/merchant/payouts"},
		{"Merchant payout destinations", a.ListMerchantSyntheticPayoutDestinations, "/merchant/payout-destinations"},
		{"Operator payouts", a.ListOperatorSyntheticPayouts, "/operator/payouts"},
		{"request Merchant wallet change", a.RequestMerchantSyntheticWalletChange, "/merchant/wallet-changes"},
		{"Merchant wallet changes", a.ListMerchantSyntheticWalletChanges, "/merchant/wallet-changes"},
		{"Merchant review queue", a.ListOperatorMerchantSyntheticWalletChanges, "/operator/merchant-wallet-changes"},
		{"request Captain wallet change", a.RequestCaptainSyntheticWalletChange, "/captain/wallet-changes"},
		{"Captain wallet changes", a.ListCaptainSyntheticWalletChanges, "/captain/wallet-changes"},
		{"Captain review queue", a.ListOperatorCaptainSyntheticWalletChanges, "/operator/captain-wallet-changes"},
		{"ledger accounts", a.ListOperatorLedgerAccounts, "/operator/ledger/accounts"},
		{"ledger entries", a.ListOperatorLedgerEntries, "/operator/ledger/entries"},
		{"commissions", a.ListOperatorStoreCommissions, "/operator/commissions"},
		{"commission policies", a.ListOperatorStoreCommissionPolicies, "/operator/commission-policies"},
		{"unsettled orders", a.ListUnsettledOrders, "/operator/orders/unsettled"},
		{"customer wallets", a.GetCustomerWallets, "/wallet"},
		{"merchant wallets", a.GetMerchantWallets, "/merchant/wallets"},
	} {
		w := httptest.NewRecorder()
		tc.call(w, httptest.NewRequest(http.MethodGet, tc.path, nil))
		assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
	}
	for _, call := range []func(http.ResponseWriter, *http.Request, uuid.UUID){
		a.GetMerchantSyntheticWalletChange, a.GetOperatorMerchantSyntheticWalletChange, a.ReviewMerchantSyntheticWalletChange,
		a.GetCaptainSyntheticWalletChange, a.GetOperatorCaptainSyntheticWalletChange, a.ReviewCaptainSyntheticWalletChange,
		a.GetMerchantSyntheticPayout, a.GetOperatorSyntheticPayout, a.ReviewSyntheticPayout, a.ReconcileSyntheticPayout, a.CancelMerchantSyntheticPayout,
	} {
		w := httptest.NewRecorder()
		call(w, httptest.NewRequest(http.MethodGet, "/merchant/wallet-changes", nil), uuid.New())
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
	a.SetStoreCommissionPolicy(w, httptest.NewRequest(http.MethodPut, "/operator/stores/1/commission-policy", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)

	w = httptest.NewRecorder()
	a.SettleOrderByPolicy(w, httptest.NewRequest(http.MethodPost, "/operator/orders/1/settle", nil), 1)
	assertRejection(t, w, http.StatusUnauthorized, httpapi.Unauthorized)
}
