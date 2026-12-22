package finance

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a *Finance) ConfigureSyntheticPaymentProvider(origin, token string, client *http.Client) {
	a.providerOrigin, a.providerToken, a.providerClient = origin, token, client
}

func (a *Finance) ConfigureSyntheticPayoutToken(token string) {
	a.payoutToken = token
}

type syntheticTransfer struct {
	Provider        string `json:"provider"`
	Reference       string `json:"reference"`
	WalletReference string `json:"walletReference"`
	Status          string `json:"status"`
	Currency        string `json:"currency"`
	GrossMinor      int64  `json:"grossMinor"`
	FeeMinor        int64  `json:"feeMinor"`
	NetMinor        int64  `json:"netMinor"`
}

func validSyntheticReference(provider, reference string) (uuid.UUID, bool) {
	id, err := uuid.Parse(reference)
	return id, (provider == "synthetic-a" || provider == "synthetic-b") && err == nil && id != uuid.Nil && id.String() == reference
}

// Provider B reports a transaction state and nested monetary amounts.
type syntheticBTransaction struct {
	TransactionID string `json:"transactionId"`
	WalletID      string `json:"walletId"`
	State         string `json:"state"`
	Amount        struct {
		Currency string `json:"currency"`
		Gross    int64  `json:"gross"`
		Fee      int64  `json:"fee"`
		Net      int64  `json:"net"`
	} `json:"amount"`
}

func decodeSyntheticTransfer(raw []byte, provider string) (syntheticTransfer, bool) {
	var transfer syntheticTransfer
	decoder := json.NewDecoder(strings.NewReader(string(raw)))
	decoder.DisallowUnknownFields()
	if provider == "synthetic-b" {
		fields, ok := httpapi.DecodeObjectFields(strings.NewReader(string(raw)), 4096, "transactionId", "walletId", "state", "amount")
		if !ok {
			return transfer, false
		}
		amount, ok := fields["amount"].(map[string]any)
		if !ok || len(amount) != 4 {
			return transfer, false
		}
		for _, key := range []string{"currency", "gross", "fee", "net"} {
			if _, ok := amount[key]; !ok {
				return transfer, false
			}
		}
		// Validate nested duplicate keys as well as the outer envelope.
		var envelope struct {
			Amount json.RawMessage `json:"amount"`
		}
		if json.Unmarshal(raw, &envelope) != nil {
			return transfer, false
		}
		if _, ok = httpapi.DecodeObjectFields(strings.NewReader(string(envelope.Amount)), 4096, "currency", "gross", "fee", "net"); !ok {
			return transfer, false
		}
		var b syntheticBTransaction
		if decoder.Decode(&b) != nil || decoder.Decode(new(any)) != io.EOF {
			return transfer, false
		}
		status, ok := map[string]string{"waiting": "pending", "settled": "confirmed", "declined": "failed"}[b.State]
		if !ok {
			return transfer, false
		}
		return syntheticTransfer{provider, b.TransactionID, b.WalletID, status, b.Amount.Currency, b.Amount.Gross, b.Amount.Fee, b.Amount.Net}, true
	}
	if _, ok := httpapi.DecodeObjectFields(strings.NewReader(string(raw)), 4096,
		"provider", "reference", "walletReference", "status", "currency", "grossMinor", "feeMinor", "netMinor"); !ok {
		return transfer, false
	}
	if decoder.Decode(&transfer) != nil || decoder.Decode(new(any)) != io.EOF {
		return transfer, false
	}
	return transfer, true
}

func (a Finance) readSyntheticTransfer(ctx context.Context, provider string, reference uuid.UUID) (syntheticTransfer, uuid.UUID, int) {
	var transfer syntheticTransfer
	if a.providerClient == nil {
		return transfer, uuid.Nil, 503
	}
	path := "/transfers/" + provider + "/" + reference.String()
	if provider == "synthetic-b" {
		path = "/v2/transactions/" + reference.String()
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, a.providerOrigin+path, nil)
	if err != nil {
		return transfer, uuid.Nil, 503
	}
	req.Header.Set("Authorization", "Bearer "+a.providerToken)
	response, err := a.providerClient.Do(req)
	if err != nil {
		return transfer, uuid.Nil, 503
	}
	defer response.Body.Close()
	if response.StatusCode == 404 {
		return transfer, uuid.Nil, 404
	}
	if response.StatusCode != 200 {
		return transfer, uuid.Nil, 503
	}
	raw, err := io.ReadAll(io.LimitReader(response.Body, 4097))
	if err != nil || len(raw) > 4096 {
		return transfer, uuid.Nil, 503
	}
	transfer, valid := decodeSyntheticTransfer(raw, provider)
	if !valid {
		return transfer, uuid.Nil, 503
	}
	wallet, err := uuid.Parse(transfer.WalletReference)
	if err != nil || wallet == uuid.Nil || wallet.String() != transfer.WalletReference ||
		transfer.Provider != provider || transfer.Reference != reference.String() ||
		(transfer.Status != "pending" && transfer.Status != "confirmed" && transfer.Status != "failed") ||
		!httpapi.ValidCurrencyCodeSyntax(transfer.Currency) || transfer.GrossMinor < 1 || transfer.GrossMinor > 9007199254740991 ||
		transfer.FeeMinor < 0 || transfer.FeeMinor >= transfer.GrossMinor || transfer.NetMinor != transfer.GrossMinor-transfer.FeeMinor {
		return transfer, uuid.Nil, 503
	}
	return transfer, wallet, 200
}

func (a Finance) ReconcileSyntheticTopup(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "provider", "reference")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	provider, pOK := fields["provider"].(string)
	reference, rOK := fields["reference"].(string)
	id, valid := validSyntheticReference(provider, reference)
	if !pOK || !rOK || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	// Terminal results survive provider outages or restarts. Reauthorize at
	// the Finance owner before returning a durable receipt.
	saved, err := a.queries.OperatorSyntheticTopup(r.Context(), financequeries.OperatorSyntheticTopupParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Provider: provider, TransferRef: pgtype.UUID{Bytes: id, Valid: true},
	})
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "42501" {
			httpapi.WriteError(w, 403)
		} else {
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(saved) > 0 && string(saved) != "null" {
		httpapi.WriteJSON(w, 200, json.RawMessage(saved))
		return
	}
	transfer, wallet, status := a.readSyntheticTransfer(r.Context(), provider, id)
	if status != 200 {
		httpapi.WriteError(w, status)
		return
	}
	receipt, err := a.queries.ReconcileSyntheticTopup(r.Context(), financequeries.ReconcileSyntheticTopupParams{
		OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true}, Provider: provider,
		TransferRef: pgtype.UUID{Bytes: id, Valid: true}, WalletRef: pgtype.UUID{Bytes: wallet, Valid: true},
		Outcome: transfer.Status, Currency: transfer.Currency, Gross: transfer.GrossMinor, Fee: transfer.FeeMinor, Net: transfer.NetMinor,
	})
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) {
			switch pgErr.Code {
			case "42501":
				httpapi.WriteError(w, 403)
				return
			case "22023":
				httpapi.WriteError(w, 400)
				return
			case "23505", "22003":
				httpapi.WriteError(w, 409)
				return
			}
		}
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(receipt))
}

func (a Finance) GetCustomerSyntheticTopup(w http.ResponseWriter, r *http.Request, provider string, reference uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	id, valid := validSyntheticReference(provider, reference.String())
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.CustomerSyntheticTopup(r.Context(), financequeries.CustomerSyntheticTopupParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Provider: provider, TransferRef: pgtype.UUID{Bytes: id, Valid: true},
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(receipt) == 0 || string(receipt) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(receipt))
}
