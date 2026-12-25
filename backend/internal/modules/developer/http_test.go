package developer

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
)

type stubWriter struct {
	id      int64
	nextRev int64
	err     error
}

func (s stubWriter) CreateCredential(context.Context, uuid.UUID, string, Credential, *time.Time) (int64, error) {
	return s.id, s.err
}
func (s stubWriter) RevokeCredential(context.Context, uuid.UUID, int64, int64) (int64, error) {
	return s.nextRev, s.err
}
func (s stubWriter) CreateWebhookEndpoint(context.Context, uuid.UUID, string, string, []string, string) (int64, error) {
	return s.id, s.err
}

type stubReader struct {
	creds      []CredentialRecord
	deliveries []DeliveryRecord
	err        error
}

func (s stubReader) ListCredentials(context.Context, uuid.UUID, *string) ([]CredentialRecord, error) {
	return s.creds, s.err
}

func (s stubReader) ListRedactedDeliveries(context.Context, uuid.UUID, *int64, *int64) ([]DeliveryRecord, error) {
	return s.deliveries, s.err
}

func TestHandleListCredentialsAndDenial(t *testing.T) {
	sub := uuid.New()
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return sub, true }

	h := NewHandler(stubReader{err: ErrAccessDenied}, allow)
	rec := httptest.NewRecorder()
	h.HandleListCredentials(rec, httptest.NewRequest(http.MethodGet, "/operator/developer/credentials", nil))
	if rec.Code != http.StatusForbidden {
		t.Fatalf("expected 403, got %d", rec.Code)
	}
	if rec.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("expected Cache-Control: no-store")
	}

	okHandler := NewHandler(stubReader{creds: []CredentialRecord{{ID: 1, OwnerScope: "tenant-a", KeyPrefix: "btw_abcdef12", State: "active"}}}, allow)
	rec = httptest.NewRecorder()
	okHandler.HandleListCredentials(rec, httptest.NewRequest(http.MethodGet, "/operator/developer/credentials?ownerScope=tenant-a", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d", rec.Code)
	}
	var body struct {
		Items []CredentialRecord `json:"items"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil || len(body.Items) != 1 {
		t.Fatalf("unexpected body: %s err=%v", rec.Body.String(), err)
	}

	rec = httptest.NewRecorder()
	okHandler.HandleListCredentials(rec, httptest.NewRequest(http.MethodGet, "/operator/developer/credentials?ownerScope="+strings.Repeat("a", 129), nil))
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 on oversized ownerScope, got %d", rec.Code)
	}
}

func TestHandleListDeliveriesValidation(t *testing.T) {
	sub := uuid.New()
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return sub, true }
	h := NewHandler(stubReader{}, allow)

	for _, url := range []string{
		"/operator/developer/deliveries?endpointId=0",
		"/operator/developer/deliveries?before=-5",
		"/operator/developer/deliveries?before=abc",
	} {
		rec := httptest.NewRecorder()
		h.HandleListDeliveries(rec, httptest.NewRequest(http.MethodGet, url, nil))
		if rec.Code != http.StatusBadRequest {
			t.Fatalf("expected 400 for %s, got %d", url, rec.Code)
		}
	}

	rec := httptest.NewRecorder()
	h.HandleListDeliveries(rec, httptest.NewRequest(http.MethodGet, "/operator/developer/deliveries?endpointId=1&before=10", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d", rec.Code)
	}
}

func TestHandleDeveloperWrites(t *testing.T) {
	sub := uuid.New()
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return sub, true }
	h := NewHandler(stubReader{}, allow).WithWriter(stubWriter{id: 15, nextRev: 2})

	rec := httptest.NewRecorder()
	h.HandleCreateCredential(rec, httptest.NewRequest(http.MethodPost, "/operator/developer/credentials",
		strings.NewReader(`{"ownerScope":"tenant-a","scopes":["orders:read"]}`)))
	if rec.Code != http.StatusCreated || !strings.Contains(rec.Body.String(), `"token":"btw_`) {
		t.Fatalf("expected 201 with one-time token, got %d %s", rec.Code, rec.Body.String())
	}

	rec = httptest.NewRecorder()
	h.HandleCreateWebhookEndpoint(rec, httptest.NewRequest(http.MethodPost, "/operator/developer/webhooks",
		strings.NewReader(`{"ownerScope":"tenant-a","url":"http://127.0.0.1/hook","events":["order.completed"]}`)))
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 on SSRF loopback destination, got %d", rec.Code)
	}

	rec = httptest.NewRecorder()
	h.HandleCreateWebhookEndpoint(rec, httptest.NewRequest(http.MethodPost, "/operator/developer/webhooks",
		strings.NewReader(`{"ownerScope":"tenant-a","url":"https://hooks.example.com/bthwani","events":["order.completed"]}`)))
	if rec.Code != http.StatusCreated || !strings.Contains(rec.Body.String(), `"signingSecret":"whsec_`) {
		t.Fatalf("expected 201 with one-time signing secret, got %d %s", rec.Code, rec.Body.String())
	}

	conflict := NewHandler(stubReader{}, allow).WithWriter(stubWriter{err: ErrConflict})
	rec = httptest.NewRecorder()
	conflict.HandleRevokeCredential(rec, httptest.NewRequest(http.MethodPost, "/operator/developer/credentials/15/revoke",
		strings.NewReader(`{"revision":1}`)), 15)
	if rec.Code != http.StatusConflict {
		t.Fatalf("expected 409 on revoke conflict, got %d", rec.Code)
	}
}
