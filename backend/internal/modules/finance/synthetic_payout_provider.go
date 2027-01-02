package finance

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/platform/observability"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type payoutIntent struct {
	Provider        string `json:"provider"`
	Reference       string `json:"reference"`
	WalletReference string `json:"walletReference"`
	OwnerSubject    string `json:"ownerSubject"`
	AmountMinor     int64  `json:"amountMinor"`
	Currency        string `json:"currency"`
}

func (a Finance) payoutProviderRequest(r *http.Request, method string, intent payoutIntent) (string, int) {
	if a.providerClient == nil || a.payoutToken == "" {
		return "", 503
	}
	var body io.Reader
	if method == http.MethodPut {
		raw, err := json.Marshal(intent)
		if err != nil {
			return "", 503
		}
		body = bytes.NewReader(raw)
	}
	req, err := http.NewRequestWithContext(r.Context(), method, a.providerOrigin+"/payouts/"+intent.Reference, body)
	if err != nil {
		return "", 503
	}
	req.Header.Set("Authorization", "Bearer "+a.payoutToken)
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	response, err := observability.DoDependency(a.providerClient, req, observability.PaymentProvider)
	if err != nil {
		return "", 503
	}
	defer response.Body.Close()
	if response.StatusCode == 404 && method == http.MethodGet {
		return "", 404
	}
	if response.StatusCode != 200 {
		return "", 503
	}
	raw, err := io.ReadAll(io.LimitReader(response.Body, 4097))
	if err != nil || len(raw) > 4096 {
		return "", 503
	}
	if _, ok := httpapi.DecodeObjectFields(bytes.NewReader(raw), 4096,
		"provider", "reference", "walletReference", "ownerSubject", "amountMinor", "currency", "status"); !ok {
		return "", 503
	}
	var result struct {
		payoutIntent
		Status string `json:"status"`
	}
	if json.Unmarshal(raw, &result) != nil || result.payoutIntent != intent ||
		(result.Status != "pending" && result.Status != "confirmed" && result.Status != "failed") {
		return "", 503
	}
	return result.Status, 200
}
