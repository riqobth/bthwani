package developer

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
)

func TestGenerateAndVerifyCredential(t *testing.T) {
	token, cred, err := GenerateCredential([]string{"orders:read", "orders:read", "webhooks:write"})
	if err != nil {
		t.Fatalf("GenerateCredential failed: %v", err)
	}
	if !strings.HasPrefix(token, cred.KeyPrefix+"_") {
		t.Fatalf("expected token %q to start with prefix %q_", token, cred.KeyPrefix)
	}
	if len(cred.Scopes) != 2 {
		t.Fatalf("expected deduplicated 2 scopes, got %v", cred.Scopes)
	}
	if !VerifySecret(token, cred.SecretHash) {
		t.Fatal("expected VerifySecret to accept generated token")
	}
	if VerifySecret(token+"x", cred.SecretHash) {
		t.Fatal("expected VerifySecret to reject tampered token")
	}
	if VerifySecret(token, "short") {
		t.Fatal("expected VerifySecret to reject short hash")
	}
	if !HasScope(cred.Scopes, "orders:read") || HasScope(cred.Scopes, "orders:write") {
		t.Fatal("unexpected HasScope behavior")
	}
	if HasScope(cred.Scopes, "BAD:SCOPE") {
		t.Fatal("expected invalid scope rejected")
	}
	if _, _, err := GenerateCredential(nil); !errors.Is(err, ErrInvalidScope) {
		t.Fatalf("expected ErrInvalidScope for empty scopes, got %v", err)
	}
	if _, _, err := GenerateCredential([]string{"invalid"}); !errors.Is(err, ErrInvalidScope) {
		t.Fatalf("expected ErrInvalidScope for malformed scope, got %v", err)
	}
}

func TestIssueCredentialRetriesOnlyPrefixCollisions(t *testing.T) {
	attempts := 0
	generate := func() (string, Credential, error) {
		attempts++
		return "token", Credential{KeyPrefix: "prefix"}, nil
	}
	_, _, err := issueCredential(generate, func(Credential) error {
		if attempts < 3 {
			return ErrCredentialPrefixConflict
		}
		return nil
	})
	if err != nil || attempts != 3 {
		t.Fatalf("expected collision retry, got %d attempts and %v", attempts, err)
	}
	attempts = 0
	_, _, err = issueCredential(generate, func(Credential) error { return ErrConflict })
	if !errors.Is(err, ErrConflict) || attempts != 1 {
		t.Fatalf("unexpected retry of another outcome: %d, %v", attempts, err)
	}
}

func TestValidateWebhookDestinationSSRF(t *testing.T) {
	rejected := []string{
		"http://example.com/hook",
		"https://localhost/hook",
		"https://sub.localhost/hook",
		"https://127.0.0.1/hook",
		"https://10.0.0.1/hook",
		"https://169.254.169.254/latest/meta-data",
		"https://[::1]/hook",
		"https://user:pass@example.com/hook",
		"https:///missing-host",
	}
	for _, raw := range rejected {
		t.Run("reject_"+raw, func(t *testing.T) {
			if _, err := ValidateWebhookDestination(raw, false); !errors.Is(err, ErrInvalidDestination) {
				t.Fatalf("expected ErrInvalidDestination for %q, got %v", raw, err)
			}
		})
	}
	if _, err := ValidateWebhookDestination("https://hooks.example.com/events", false); err != nil {
		t.Fatalf("expected valid https destination accepted, got %v", err)
	}
	if _, err := ValidateWebhookDestination("http://127.0.0.1:8080/hook", false); !errors.Is(err, ErrInvalidDestination) {
		t.Fatal("expected loopback http rejected when allowLoopbackHTTP=false")
	}
	if _, err := ValidateWebhookDestination("http://127.0.0.1:8080/hook", true); err != nil {
		t.Fatalf("expected loopback http accepted when allowLoopbackHTTP=true, got %v", err)
	}
}

func TestWebhookSignVerifyAndRedact(t *testing.T) {
	now := time.Unix(1700000000, 0).UTC()
	body := []byte(`{"event":"order.created"}`)
	sig, ts, err := SignWebhook("secret-key", "evt-1", now, body)
	if err != nil {
		t.Fatalf("SignWebhook failed: %v", err)
	}
	if err := VerifyWebhookSignature("secret-key", "evt-1", ts, sig, body, now, 5*time.Minute); err != nil {
		t.Fatalf("VerifyWebhookSignature failed: %v", err)
	}
	if err := VerifyWebhookSignature("secret-key", "evt-1", ts, sig, []byte(`{"tampered":true}`), now, 5*time.Minute); !errors.Is(err, ErrInvalidSignature) {
		t.Fatalf("expected ErrInvalidSignature for modified body, got %v", err)
	}
	if err := VerifyWebhookSignature("secret-key", "evt-1", ts, sig, body, now.Add(10*time.Minute), 5*time.Minute); !errors.Is(err, ErrInvalidTimestamp) {
		t.Fatalf("expected ErrInvalidTimestamp for expired timestamp, got %v", err)
	}
	if err := VerifyWebhookSignature("secret-key", "", ts, sig, body, now, 5*time.Minute); !errors.Is(err, ErrMissingEventID) {
		t.Fatalf("expected ErrMissingEventID, got %v", err)
	}

	if d, ok := NextRetryDelay(1); !ok || d != time.Minute {
		t.Fatalf("expected 1m delay for attempt 1, got (%v, %v)", d, ok)
	}
	if d, ok := NextRetryDelay(4); !ok || d != 8*time.Minute {
		t.Fatalf("expected 8m delay for attempt 4, got (%v, %v)", d, ok)
	}
	if _, ok := NextRetryDelay(MaxDeliveryAttempts); ok {
		t.Fatal("expected no retry after MaxDeliveryAttempts")
	}

	if got := RedactDiagnostic("Bearer secret123"); got != "[redacted]" {
		t.Fatalf("expected redacted diagnostic, got %q", got)
	}
	if got := RedactDiagnostic("upstream timeout"); got != "upstream timeout" {
		t.Fatalf("expected safe diagnostic preserved, got %q", got)
	}
}

func TestDeliverWebhook(t *testing.T) {
	now := time.Now().UTC().Truncate(time.Second)
	body := []byte(`{"hello":"world"}`)
	secret := "test-signing-secret"
	var gotSig, gotTS, gotEvent string
	redirectHit := false

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/ok":
			gotSig = r.Header.Get(SignatureHeader)
			gotTS = r.Header.Get(TimestampHeader)
			gotEvent = r.Header.Get(EventIDHeader)
			w.WriteHeader(http.StatusOK)
		case "/redirect":
			http.Redirect(w, r, "/target", http.StatusFound)
		case "/target":
			redirectHit = true
			w.WriteHeader(http.StatusOK)
		case "/fail":
			w.WriteHeader(http.StatusInternalServerError)
		}
	}))
	defer srv.Close()

	res, err := DeliverWebhook(context.Background(), srv.URL+"/ok", secret, "evt-ok", 1, body, now, true)
	if err != nil || res.Status != DeliveryDelivered {
		t.Fatalf("expected delivered, got (%+v, %v)", res, err)
	}
	if err := VerifyWebhookSignature(secret, gotEvent, gotTS, gotSig, body, now, time.Minute); err != nil {
		t.Fatalf("received webhook signature did not verify: %v", err)
	}

	res, _ = DeliverWebhook(context.Background(), srv.URL+"/redirect", secret, "evt-r", 1, body, now, true)
	if redirectHit || res.Status == DeliveryDelivered {
		t.Fatalf("expected redirect not followed, hit=%v res=%+v", redirectHit, res)
	}

	res, _ = DeliverWebhook(context.Background(), srv.URL+"/fail", secret, "evt-f", 1, body, now, true)
	if res.NextRetryAt == nil {
		t.Fatalf("expected retry scheduled on 500, got %+v", res)
	}

	big := make([]byte, MaxWebhookPayloadBytes+1)
	res, err = DeliverWebhook(context.Background(), srv.URL+"/ok", secret, "evt-big", 1, big, now, true)
	if err == nil || res.Status != DeliveryFailed {
		t.Fatalf("expected oversized payload rejected, got (%+v, %v)", res, err)
	}
}

func newTestCipher(t *testing.T) *SecretCipher {
	t.Helper()
	key := make([]byte, 32)
	if _, err := rand.Read(key); err != nil {
		t.Fatalf("rand.Read: %v", err)
	}
	cipher, err := NewSecretCipherFromBase64(base64.StdEncoding.EncodeToString(key))
	if err != nil {
		t.Fatalf("NewSecretCipherFromBase64: %v", err)
	}
	return cipher
}

func TestSecretCipher(t *testing.T) {
	if _, err := NewSecretCipherFromBase64(""); !errors.Is(err, ErrWebhookSigningUnconfigured) {
		t.Fatalf("expected ErrWebhookSigningUnconfigured, got %v", err)
	}
	if _, err := NewSecretCipherFromBase64(base64.StdEncoding.EncodeToString([]byte("too-short"))); !errors.Is(err, ErrInvalidSigningKey) {
		t.Fatalf("expected ErrInvalidSigningKey, got %v", err)
	}
	c := newTestCipher(t)
	secret, hash, err := GenerateSigningSecret()
	if err != nil {
		t.Fatalf("GenerateSigningSecret: %v", err)
	}
	if !strings.HasPrefix(secret, "whsec_") || !VerifySecret(secret, hash) {
		t.Fatalf("unexpected generated secret/hash")
	}
	ct, err := c.Encrypt(secret)
	if err != nil {
		t.Fatalf("Encrypt: %v", err)
	}
	if ct == secret || strings.Contains(ct, secret) {
		t.Fatalf("ciphertext must not contain plaintext secret")
	}
	plain, err := c.Decrypt(ct)
	if err != nil || plain != secret {
		t.Fatalf("Decrypt mismatch: err=%v", err)
	}
	if _, err := c.Decrypt("not-valid-base64!!!"); !errors.Is(err, ErrSecretDecryptFailed) {
		t.Fatalf("expected ErrSecretDecryptFailed, got %v", err)
	}
}

type fakeDeveloperStore struct {
	mu          sync.Mutex
	nextID      int64
	creds       map[string]APICredentialRecord
	endpoints   map[int64]WebhookEndpointRecord
	ciphertexts map[int64]string
	hashes      map[int64]string
	deliveries  []fakeDelivery
	denyWrite   bool
}

type fakeDelivery struct {
	id         int64
	endpointID int64
	eventID    string
	eventType  string
	attempt    int
	status     DeliveryStatus
	httpStatus int
	diag       string
	nextRetry  *time.Time
	payload    []byte
	claimID    uuid.UUID
}

func newFakeStore() *fakeDeveloperStore {
	return &fakeDeveloperStore{
		nextID:      1,
		creds:       make(map[string]APICredentialRecord),
		endpoints:   make(map[int64]WebhookEndpointRecord),
		ciphertexts: make(map[int64]string),
		hashes:      make(map[int64]string),
	}
}

func (f *fakeDeveloperStore) ListCredentials(_ context.Context, _ uuid.UUID, _ *string, _, _ *int64) ([]CredentialRecord, error) {
	return nil, nil
}
func (f *fakeDeveloperStore) ListRedactedDeliveries(_ context.Context, _ uuid.UUID, _ *int64, _ *int64) ([]DeliveryRecord, error) {
	return nil, nil
}
func (f *fakeDeveloperStore) CreateCredential(_ context.Context, _, _ uuid.UUID, ownerScope string, cred Credential, expiresAt *time.Time) (int64, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	id := f.nextID
	f.nextID++
	f.creds[cred.KeyPrefix] = APICredentialRecord{
		ID: id, OwnerScope: ownerScope, KeyPrefix: cred.KeyPrefix, SecretHash: cred.SecretHash,
		Scopes: cred.Scopes, State: "active", ExpiresAt: expiresAt, Revision: 1,
	}
	return id, nil
}
func (f *fakeDeveloperStore) RevokeCredential(_ context.Context, _ uuid.UUID, _ int64, _ int64) (int64, error) {
	return 2, nil
}
func (f *fakeDeveloperStore) ResolveManagementRequest(_ context.Context, _, _ uuid.UUID, _ string, _ bool) (json.RawMessage, error) {
	return json.RawMessage(`{"state":"absent"}`), nil
}
func (f *fakeDeveloperStore) RotateCredential(_ context.Context, _ uuid.UUID, _ int64, _ int64, _ Credential) (RotatedCredential, error) {
	if f.denyWrite {
		return RotatedCredential{}, ErrAccessDenied
	}
	return RotatedCredential{ID: 2, OwnerScope: "store:42", KeyPrefix: "btw_12345678", Scopes: []string{"orders:read"}, Revision: 1}, nil
}
func (f *fakeDeveloperStore) LookupAPICredential(_ context.Context, keyPrefix string) (APICredentialRecord, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	rec, ok := f.creds[keyPrefix]
	if !ok {
		return APICredentialRecord{}, ErrUnauthorized
	}
	return rec, nil
}
func (f *fakeDeveloperStore) CreateWebhookEndpoint(_ context.Context, _, _ uuid.UUID, ownerScope, destinationURL string, events []string, signingSecretHash, signingSecretCiphertext string) (int64, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.denyWrite {
		return 0, ErrAccessDenied
	}
	id := f.nextID
	f.nextID++
	now := time.Now().UTC()
	f.endpoints[id] = WebhookEndpointRecord{
		ID: id, OwnerScope: ownerScope, DestinationURL: destinationURL, Events: events,
		State: "active", Revision: 1, CreatedAt: now, UpdatedAt: now,
	}
	f.hashes[id] = signingSecretHash
	f.ciphertexts[id] = signingSecretCiphertext
	return id, nil
}
func (f *fakeDeveloperStore) ListWebhookEndpoints(_ context.Context, _ uuid.UUID, ownerScope *string, _ *int64) ([]WebhookEndpointRecord, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.denyWrite {
		return nil, ErrAccessDenied
	}
	var out []WebhookEndpointRecord
	for _, ep := range f.endpoints {
		if ownerScope == nil || ep.OwnerScope == *ownerScope {
			out = append(out, ep)
		}
	}
	return out, nil
}
func (f *fakeDeveloperStore) RevokeWebhookEndpoint(_ context.Context, _ uuid.UUID, endpointID, expectedRevision int64) (int64, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.denyWrite {
		return 0, ErrAccessDenied
	}
	ep, ok := f.endpoints[endpointID]
	if !ok || ep.Revision != expectedRevision || ep.State == "disabled" {
		return 0, ErrConflict
	}
	ep.State = "disabled"
	ep.Revision++
	ep.UpdatedAt = time.Now().UTC()
	f.endpoints[endpointID] = ep
	return ep.Revision, nil
}
func (f *fakeDeveloperStore) EnqueueWebhookDelivery(_ context.Context, ownerScope, eventID, eventType string, payload []byte) (int32, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	var count int32
	for _, ep := range f.endpoints {
		if ep.OwnerScope != ownerScope || ep.State != "active" {
			continue
		}
		matched := false
		for _, ev := range ep.Events {
			if ev == eventType {
				matched = true
				break
			}
		}
		if !matched {
			continue
		}
		dup := false
		for _, d := range f.deliveries {
			if d.endpointID == ep.ID && d.eventID == eventID && d.attempt == 1 {
				dup = true
				break
			}
		}
		if dup {
			continue
		}
		id := f.nextID
		f.nextID++
		f.deliveries = append(f.deliveries, fakeDelivery{
			id: id, endpointID: ep.ID, eventID: eventID, eventType: eventType,
			attempt: 1, status: DeliveryPending, payload: append([]byte(nil), payload...),
		})
		count++
	}
	return count, nil
}
func (f *fakeDeveloperStore) ClaimPendingWebhookDeliveries(_ context.Context, claimID uuid.UUID, limit int32, _ int32) ([]ClaimedDelivery, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	var out []ClaimedDelivery
	for i := range f.deliveries {
		d := &f.deliveries[i]
		if d.status != DeliveryPending || d.claimID != uuid.Nil || d.nextRetry != nil && d.nextRetry.After(time.Now()) {
			continue
		}
		ep := f.endpoints[d.endpointID]
		if ep.State != "active" {
			continue
		}
		d.claimID = claimID
		out = append(out, ClaimedDelivery{
			DeliveryID: d.id, EndpointID: ep.ID, DestinationURL: ep.DestinationURL,
			SigningSecretCiphertext: f.ciphertexts[ep.ID], EventID: d.eventID,
			EventType: d.eventType, Attempt: d.attempt, Payload: d.payload,
		})
		if len(out) >= int(limit) {
			break
		}
	}
	return out, nil
}
func (f *fakeDeveloperStore) WebhookDispatchAllowed(_ context.Context, id int64, claim uuid.UUID) (bool, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	for _, d := range f.deliveries {
		if d.id == id && d.claimID == claim && d.status == DeliveryPending {
			return f.endpoints[d.endpointID].State == "active", nil
		}
	}
	return false, nil
}
func (f *fakeDeveloperStore) RecordWebhookDeliveryResult(_ context.Context, deliveryID int64, claimID uuid.UUID, result DeliveryResult) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	for i := range f.deliveries {
		d := &f.deliveries[i]
		if d.id != deliveryID || d.claimID != claimID {
			continue
		}
		d.status = result.Status
		d.httpStatus = result.HTTPStatus
		d.diag = result.DiagnosticCode
		d.nextRetry = result.NextRetryAt
		if (result.Status == DeliveryFailed || result.Status == DeliveryUnknown) && result.NextRetryAt != nil && d.attempt < MaxDeliveryAttempts {
			nextID := f.nextID
			f.nextID++
			f.deliveries = append(f.deliveries, fakeDelivery{
				id: nextID, endpointID: d.endpointID, eventID: d.eventID, eventType: d.eventType,
				attempt: d.attempt + 1, status: DeliveryPending, payload: d.payload, nextRetry: result.NextRetryAt,
			})
		}
		return nil
	}
	return nil
}

func TestWebhookEndpointHTTPHandlers(t *testing.T) {
	store := newFakeStore()
	opID := uuid.New()
	requireOp := func(_ http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) { return opID, true }

	// Unconfigured cipher fails closed with 503.
	unconfigured := NewHandler(store, requireOp).WithWriter(store)
	rec := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodPost, "/operator/developer/webhooks", bytes.NewBufferString(`{"requestId":"00000000-0000-4000-8000-000000000001","ownerScope":"tenant-a","destinationUrl":"https://hooks.example.com/e","events":["order.created"]}`))
	unconfigured.HandleCreateWebhookEndpoint(rec, req)
	if rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("expected 503 when cipher unconfigured, got %d", rec.Code)
	}

	cipher := newTestCipher(t)
	h := NewHandler(store, requireOp).WithWriter(store).WithWebhookCipher(cipher, false)

	// Invalid destination rejected with 400.
	rec = httptest.NewRecorder()
	req = httptest.NewRequest(http.MethodPost, "/operator/developer/webhooks", bytes.NewBufferString(`{"requestId":"00000000-0000-4000-8000-000000000001","ownerScope":"tenant-a","destinationUrl":"http://127.0.0.1:9999/hook","events":["order.created"]}`))
	h.HandleCreateWebhookEndpoint(rec, req)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for loopback http when disallowed, got %d", rec.Code)
	}

	// Valid registration returns 201 with one-time signing secret and stores hash + ciphertext.
	rec = httptest.NewRecorder()
	req = httptest.NewRequest(http.MethodPost, "/operator/developer/webhooks", bytes.NewBufferString(`{"requestId":"00000000-0000-4000-8000-000000000001","ownerScope":"tenant-a","destinationUrl":"https://hooks.example.com/events","events":["order.created","order.created"]}`))
	h.HandleCreateWebhookEndpoint(rec, req)
	if rec.Code != http.StatusCreated {
		t.Fatalf("expected 201, got %d body=%s", rec.Code, rec.Body.String())
	}
	var created struct {
		ID            int64    `json:"id"`
		SigningSecret string   `json:"signingSecret"`
		Events        []string `json:"events"`
		Revision      int64    `json:"revision"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &created); err != nil {
		t.Fatalf("unmarshal created: %v", err)
	}
	if !strings.HasPrefix(created.SigningSecret, "whsec_") || len(created.Events) != 1 {
		t.Fatalf("unexpected created payload: %+v", created)
	}
	if !VerifySecret(created.SigningSecret, store.hashes[created.ID]) {
		t.Fatalf("stored hash does not match returned signing secret")
	}
	decrypted, err := cipher.Decrypt(store.ciphertexts[created.ID])
	if err != nil || decrypted != created.SigningSecret {
		t.Fatalf("stored ciphertext does not decrypt to signing secret")
	}

	// List never returns signing secret or hash.
	rec = httptest.NewRecorder()
	req = httptest.NewRequest(http.MethodGet, "/operator/developer/webhooks?ownerScope=tenant-a", nil)
	h.HandleListWebhookEndpoints(rec, req)
	if rec.Code != http.StatusOK || strings.Contains(rec.Body.String(), created.SigningSecret) || strings.Contains(rec.Body.String(), store.hashes[created.ID]) {
		t.Fatalf("list response invalid or leaked secret: code=%d body=%s", rec.Code, rec.Body.String())
	}

	// Revoke transitions to disabled and increments revision; repeat returns 409.
	rec = httptest.NewRecorder()
	req = httptest.NewRequest(http.MethodPost, "/operator/developer/webhooks/1/revoke", bytes.NewBufferString(`{"revision":1}`))
	h.HandleRevokeWebhookEndpoint(rec, req, created.ID)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200 on revoke, got %d", rec.Code)
	}
	rec = httptest.NewRecorder()
	req = httptest.NewRequest(http.MethodPost, "/operator/developer/webhooks/1/revoke", bytes.NewBufferString(`{"revision":1}`))
	h.HandleRevokeWebhookEndpoint(rec, req, created.ID)
	if rec.Code != http.StatusConflict {
		t.Fatalf("expected 409 on stale revision revoke, got %d", rec.Code)
	}

	// Access denied returns 403.
	store.denyWrite = true
	rec = httptest.NewRecorder()
	req = httptest.NewRequest(http.MethodGet, "/operator/developer/webhooks", nil)
	h.HandleListWebhookEndpoints(rec, req)
	if rec.Code != http.StatusForbidden {
		t.Fatalf("expected 403 on ErrAccessDenied, got %d", rec.Code)
	}
}

type fakeIntegrationOrders struct {
	store int64
}

func (f *fakeIntegrationOrders) ReadIntegrationStoreOrders(_ context.Context, store int64) (json.RawMessage, error) {
	f.store = store
	return json.RawMessage(`[{"orderId":7,"storeId":42,"status":"ready","revision":"2"}]`), nil
}

func TestSyntheticConsumerAuthAndRotation(t *testing.T) {
	store := newFakeStore()
	orders := &fakeIntegrationOrders{}
	now := time.Unix(1700000000, 0).UTC()
	h := NewHandler(store, func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return uuid.Nil, false }).
		WithCredentialLookup(store).WithOrderReader(orders)
	h.now = func() time.Time { return now }

	addCred := func(ownerScope string, scopes []string, state string, expiresAt *time.Time) (string, string) {
		token, cred, err := GenerateCredential(scopes)
		if err != nil {
			t.Fatalf("GenerateCredential: %v", err)
		}
		store.creds[cred.KeyPrefix] = APICredentialRecord{
			ID: int64(len(store.creds) + 1), OwnerScope: ownerScope, KeyPrefix: cred.KeyPrefix,
			SecretHash: cred.SecretHash, Scopes: cred.Scopes, State: state, ExpiresAt: expiresAt, Revision: 1,
		}
		return token, cred.KeyPrefix
	}

	validTok, _ := addCred("store:42", []string{"orders:read"}, "active", ptrTime(now.Add(time.Hour)))
	wrongScopeTok, _ := addCred("store:42", []string{"webhooks:manage"}, "active", nil)
	expiredTok, _ := addCred("store:42", []string{"orders:read"}, "active", ptrTime(now.Add(-time.Second)))
	revokedTok, _ := addCred("store:42", []string{"orders:read"}, "revoked", nil)
	oldRotTok, oldPrefix := addCred("store:42", []string{"orders:read"}, "active", nil)
	invalidStoreTok, _ := addCred("store:042", []string{"orders:read"}, "active", nil)

	callOrders := func(token string) *httptest.ResponseRecorder {
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/developer/v1/orders", nil)
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		h.HandleConsumerOrders(rec, req)
		return rec
	}

	if rec := callOrders(""); rec.Code != http.StatusUnauthorized {
		t.Fatalf("missing token expected 401, got %d", rec.Code)
	}
	if rec := callOrders(validTok); rec.Code != http.StatusOK || !strings.Contains(rec.Body.String(), `"orderId":7`) || orders.store != 42 {
		t.Fatalf("valid token expected Store 42 orders, got %d %s", rec.Code, rec.Body.String())
	}
	if rec := callOrders(invalidStoreTok); rec.Code != http.StatusForbidden {
		t.Fatalf("invalid store scope expected 403, got %d", rec.Code)
	}
	if rec := callOrders(wrongScopeTok); rec.Code != http.StatusForbidden {
		t.Fatalf("wrong scope expected 403, got %d", rec.Code)
	}
	if rec := callOrders(expiredTok); rec.Code != http.StatusUnauthorized {
		t.Fatalf("expired token expected 401, got %d", rec.Code)
	}
	if rec := callOrders(revokedTok); rec.Code != http.StatusUnauthorized {
		t.Fatalf("revoked token expected 401, got %d", rec.Code)
	}

	// Simulate rotation: old credential marked rotated, new credential active.
	old := store.creds[oldPrefix]
	old.State = "rotated"
	store.creds[oldPrefix] = old
	newRotTok, _ := addCred("store:42", []string{"orders:read"}, "active", nil)
	if rec := callOrders(oldRotTok); rec.Code != http.StatusUnauthorized {
		t.Fatalf("rotated old token expected 401, got %d", rec.Code)
	}
	if rec := callOrders(newRotTok); rec.Code != http.StatusOK {
		t.Fatalf("rotated new token expected 200, got %d", rec.Code)
	}
}

func TestDurableWebhookDeliveryRunner(t *testing.T) {
	store := newFakeStore()
	cipher := newTestCipher(t)
	now := time.Now().UTC().Truncate(time.Second)

	var seenEventIDs []string
	var attemptCount int
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		attemptCount++
		seenEventIDs = append(seenEventIDs, r.Header.Get(EventIDHeader))
		if attemptCount == 1 {
			w.WriteHeader(http.StatusInternalServerError)
			return
		}
		w.WriteHeader(http.StatusOK)
	}))
	defer srv.Close()

	secret, hash, err := GenerateSigningSecret()
	if err != nil {
		t.Fatalf("GenerateSigningSecret: %v", err)
	}
	ct, err := cipher.Encrypt(secret)
	if err != nil {
		t.Fatalf("Encrypt: %v", err)
	}
	_, err = store.CreateWebhookEndpoint(context.Background(), uuid.New(), uuid.New(), "tenant-a", srv.URL, []string{"order.created"}, hash, ct)
	if err != nil {
		t.Fatalf("CreateWebhookEndpoint: %v", err)
	}

	payload := []byte(`{"orderId":"ord-1"}`)
	n1, err := store.EnqueueWebhookDelivery(context.Background(), "tenant-a", "evt-42", "order.created", payload)
	if err != nil || n1 != 1 {
		t.Fatalf("expected 1 enqueued, got (%d, %v)", n1, err)
	}
	// Duplicate event_id is deduplicated.
	n2, err := store.EnqueueWebhookDelivery(context.Background(), "tenant-a", "evt-42", "order.created", payload)
	if err != nil || n2 != 0 {
		t.Fatalf("expected duplicate ignored (0), got (%d, %v)", n2, err)
	}

	runner := NewDeliveryRunner(store, cipher, true)
	runner.now = func() time.Time { return now }

	// Attempt 1 fails with 500 -> schedules attempt 2 preserving event_id.
	if processed, err := runner.ProcessOnce(context.Background()); err != nil || processed != 1 {
		t.Fatalf("attempt 1 process failed: (%d, %v)", processed, err)
	}
	if len(store.deliveries) != 2 || store.deliveries[0].status != DeliveryFailed || store.deliveries[1].attempt != 2 || store.deliveries[1].eventID != "evt-42" {
		t.Fatalf("expected retry attempt 2 queued with same event_id, got %+v", store.deliveries)
	}

	// Attempt 2 succeeds.
	store.deliveries[1].nextRetry = nil // Advance this fake queue entry to its due time.
	if processed, err := runner.ProcessOnce(context.Background()); err != nil || processed != 1 {
		t.Fatalf("attempt 2 process failed: (%d, %v)", processed, err)
	}
	if store.deliveries[1].status != DeliveryDelivered {
		t.Fatalf("expected delivered on attempt 2, got %+v", store.deliveries[1])
	}
	if len(seenEventIDs) != 2 || seenEventIDs[0] != "evt-42" || seenEventIDs[1] != "evt-42" {
		t.Fatalf("expected original event_id preserved across attempts, got %v", seenEventIDs)
	}
	for _, d := range store.deliveries {
		if strings.Contains(d.diag, secret) || strings.Contains(d.diag, "whsec_") {
			t.Fatalf("diagnostic leaked secret: %q", d.diag)
		}
	}
}

func ptrTime(t time.Time) *time.Time { return &t }
