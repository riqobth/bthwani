package developer

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
)

// Reader abstracts authorized developer-administration reads for HTTP handlers.
type Reader interface {
	ListCredentials(ctx context.Context, subject uuid.UUID, ownerScope *string, before, target *int64) ([]CredentialRecord, error)
	ListRedactedDeliveries(ctx context.Context, subject uuid.UUID, endpointID *int64, beforeID *int64) ([]DeliveryRecord, error)
	ListWebhookEndpoints(ctx context.Context, subject uuid.UUID, ownerScope *string, before *int64) ([]WebhookEndpointRecord, error)
}

// OrderReader reads the Commerce projection for a verified Store integration.
type OrderReader interface {
	ReadIntegrationStoreOrders(context.Context, int64) (json.RawMessage, error)
}

// Writer abstracts authorized developer-administration writes for HTTP handlers.
type Writer interface {
	ResolveManagementRequest(ctx context.Context, subject, requestID uuid.UUID, kind string, abandon bool) (json.RawMessage, error)
	CreateCredential(ctx context.Context, subject, requestID uuid.UUID, ownerScope string, cred Credential, expiresAt *time.Time) (int64, error)
	RevokeCredential(ctx context.Context, subject uuid.UUID, credentialID, expectedRevision int64) (int64, error)
	RotateCredential(ctx context.Context, subject uuid.UUID, credentialID, expectedRevision int64, cred Credential) (RotatedCredential, error)
	CreateWebhookEndpoint(ctx context.Context, subject, requestID uuid.UUID, ownerScope, destinationURL string, events []string, signingSecretHash, signingSecretCiphertext string) (int64, error)
	RevokeWebhookEndpoint(ctx context.Context, subject uuid.UUID, endpointID, expectedRevision int64) (int64, error)
}

// Handler serves Operator developer-administration and scoped synthetic consumer HTTP endpoints.
type Handler struct {
	reader            Reader
	writer            Writer
	credentialLookup  CredentialLookup
	orders            OrderReader
	cipher            *SecretCipher
	allowLoopbackHTTP bool
	now               func() time.Time
	requireOperator   func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func NewHandler(reader Reader, requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Handler {
	return &Handler{
		reader:          reader,
		requireOperator: requireOperator,
		now:             func() time.Time { return time.Now().UTC() },
	}
}

func (h *Handler) WithWriter(writer Writer) *Handler {
	h.writer = writer
	return h
}

func (h *Handler) WithWebhookCipher(cipher *SecretCipher, allowLoopbackHTTP bool) *Handler {
	h.cipher = cipher
	h.allowLoopbackHTTP = allowLoopbackHTTP
	return h
}

func (h *Handler) WithCredentialLookup(lookup CredentialLookup) *Handler {
	h.credentialLookup = lookup
	return h
}

func (h *Handler) WithOrderReader(orders OrderReader) *Handler {
	h.orders = orders
	return h
}

func (h *Handler) HandleListCredentials(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	var ownerScope *string
	if raw := strings.TrimSpace(r.URL.Query().Get("ownerScope")); raw != "" {
		if len(raw) > 128 {
			http.Error(w, "invalid ownerScope", http.StatusBadRequest)
			return
		}
		ownerScope = &raw
	}
	before, valid := parseOptionalPositiveInt64(r.URL.Query().Get("before"))
	if !valid {
		http.Error(w, "invalid before", http.StatusBadRequest)
		return
	}
	target, valid := parseOptionalPositiveInt64(r.URL.Query().Get("id"))
	if !valid {
		http.Error(w, "invalid id", http.StatusBadRequest)
		return
	}
	rows, err := h.reader.ListCredentials(r.Context(), subject, ownerScope, before, target)
	if err != nil {
		if errors.Is(err, ErrAccessDenied) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	if rows == nil {
		rows = []CredentialRecord{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": rows})
}

func (h *Handler) HandleListDeliveries(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	endpointID, ok := parseOptionalPositiveInt64(r.URL.Query().Get("endpointId"))
	if !ok {
		http.Error(w, "invalid endpointId", http.StatusBadRequest)
		return
	}
	beforeID, ok := parseOptionalPositiveInt64(r.URL.Query().Get("before"))
	if !ok {
		http.Error(w, "invalid before", http.StatusBadRequest)
		return
	}
	rows, err := h.reader.ListRedactedDeliveries(r.Context(), subject, endpointID, beforeID)
	if err != nil {
		if errors.Is(err, ErrAccessDenied) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	if rows == nil {
		rows = []DeliveryRecord{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": rows})
}

func parseOptionalPositiveInt64(raw string) (*int64, bool) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return nil, true
	}
	v, err := strconv.ParseInt(raw, 10, 64)
	if err != nil || v < 1 {
		return nil, false
	}
	return &v, true
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

// Retry only a rejected prefix collision. Other write outcomes may be unknown.
func issueCredential(generate func() (string, Credential, error), persist func(Credential) error) (string, Credential, error) {
	for attempt := 0; attempt < 5; attempt++ {
		token, cred, err := generate()
		if err != nil {
			return "", Credential{}, err
		}
		if err = persist(cred); !errors.Is(err, ErrCredentialPrefixConflict) {
			return token, cred, err
		}
	}
	return "", Credential{}, ErrCredentialPrefixConflict
}

func (h *Handler) HandleCreateCredential(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if h.writer == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	var req struct {
		RequestID  uuid.UUID  `json:"requestId"`
		OwnerScope string     `json:"ownerScope"`
		Scopes     []string   `json:"scopes"`
		ExpiresAt  *time.Time `json:"expiresAt"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16384)).Decode(&req); err != nil {
		http.Error(w, "invalid body", http.StatusBadRequest)
		return
	}
	if req.RequestID == uuid.Nil {
		http.Error(w, "invalid requestId", http.StatusBadRequest)
		return
	}
	req.OwnerScope = strings.TrimSpace(req.OwnerScope)
	if req.OwnerScope == "" || len(req.OwnerScope) > 128 {
		http.Error(w, "invalid ownerScope", http.StatusBadRequest)
		return
	}
	if req.ExpiresAt != nil && !req.ExpiresAt.After(h.now()) {
		http.Error(w, "invalid expiry", http.StatusBadRequest)
		return
	}
	var id int64
	token, cred, err := issueCredential(func() (string, Credential, error) {
		return GenerateCredential(req.Scopes)
	}, func(cred Credential) error {
		var err error
		id, err = h.writer.CreateCredential(r.Context(), subject, req.RequestID, req.OwnerScope, cred, req.ExpiresAt)
		return err
	})
	if err != nil {
		if errors.Is(err, ErrInvalidScope) {
			http.Error(w, "invalid scopes", http.StatusBadRequest)
			return
		}
		if errors.Is(err, ErrConflict) {
			http.Error(w, "conflict", http.StatusConflict)
			return
		}
		if errors.Is(err, ErrAccessDenied) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{
		"id":         id,
		"ownerScope": req.OwnerScope,
		"keyPrefix":  cred.KeyPrefix,
		"scopes":     cred.Scopes,
		"token":      token,
		"revision":   1,
	})
}

func (h *Handler) HandleRevokeCredential(w http.ResponseWriter, r *http.Request, credentialID int64) {
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if h.writer == nil || credentialID < 1 {
		http.Error(w, "invalid request", http.StatusBadRequest)
		return
	}
	var req struct {
		Revision int64 `json:"revision"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&req); err != nil || req.Revision < 1 {
		http.Error(w, "invalid revision", http.StatusBadRequest)
		return
	}
	nextRev, err := h.writer.RevokeCredential(r.Context(), subject, credentialID, req.Revision)
	if err != nil {
		if errors.Is(err, ErrAccessDenied) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		if errors.Is(err, ErrConflict) {
			http.Error(w, "conflict", http.StatusConflict)
			return
		}
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"id": credentialID, "state": "revoked", "revision": nextRev})
}

func (h *Handler) HandleRotateCredential(w http.ResponseWriter, r *http.Request, credentialID int64) {
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if h.writer == nil || credentialID < 1 {
		http.Error(w, "invalid request", http.StatusBadRequest)
		return
	}
	var req struct {
		Revision int64 `json:"revision"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&req); err != nil || req.Revision < 1 {
		http.Error(w, "invalid revision", http.StatusBadRequest)
		return
	}
	var result RotatedCredential
	token, _, err := issueCredential(generateCredentialSecret, func(cred Credential) error {
		var err error
		result, err = h.writer.RotateCredential(r.Context(), subject, credentialID, req.Revision, cred)
		return err
	})
	switch {
	case errors.Is(err, ErrAccessDenied):
		http.Error(w, "forbidden", http.StatusForbidden)
	case errors.Is(err, ErrConflict):
		http.Error(w, "conflict", http.StatusConflict)
	case err != nil:
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
	default:
		writeJSON(w, http.StatusOK, struct {
			RotatedCredential
			Token string `json:"token"`
		}{result, token})
	}
}

func normalizeWebhookEvents(raw []string) ([]string, bool) {
	if len(raw) == 0 || len(raw) > 64 {
		return nil, false
	}
	clean := make([]string, 0, len(raw))
	seen := make(map[string]struct{}, len(raw))
	for _, ev := range raw {
		ev = strings.TrimSpace(ev)
		if ev == "" || len(ev) > 128 {
			return nil, false
		}
		for _, r := range ev {
			isValid := (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9') || r == '.' || r == '_' || r == '-' || r == ':'
			if !isValid {
				return nil, false
			}
		}
		if _, ok := seen[ev]; !ok {
			seen[ev] = struct{}{}
			clean = append(clean, ev)
		}
	}
	return clean, len(clean) > 0
}

func (h *Handler) HandleCreateWebhookEndpoint(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if h.writer == nil || h.cipher == nil {
		http.Error(w, "webhook signing service unavailable", http.StatusServiceUnavailable)
		return
	}
	var req struct {
		RequestID      uuid.UUID `json:"requestId"`
		OwnerScope     string    `json:"ownerScope"`
		DestinationURL string    `json:"destinationUrl"`
		Events         []string  `json:"events"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16384)).Decode(&req); err != nil {
		http.Error(w, "invalid body", http.StatusBadRequest)
		return
	}
	if req.RequestID == uuid.Nil {
		http.Error(w, "invalid requestId", http.StatusBadRequest)
		return
	}
	req.OwnerScope = strings.TrimSpace(req.OwnerScope)
	if req.OwnerScope == "" || len(req.OwnerScope) > 128 {
		http.Error(w, "invalid ownerScope", http.StatusBadRequest)
		return
	}
	u, err := ValidateWebhookDestination(req.DestinationURL, h.allowLoopbackHTTP)
	if err != nil {
		http.Error(w, "invalid destinationUrl", http.StatusBadRequest)
		return
	}
	events, ok := normalizeWebhookEvents(req.Events)
	if !ok {
		http.Error(w, "invalid events", http.StatusBadRequest)
		return
	}
	signingSecret, signingHash, err := GenerateSigningSecret()
	if err != nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	ciphertext, err := h.cipher.Encrypt(signingSecret)
	if err != nil {
		http.Error(w, "webhook signing service unavailable", http.StatusServiceUnavailable)
		return
	}
	id, err := h.writer.CreateWebhookEndpoint(r.Context(), subject, req.RequestID, req.OwnerScope, u.String(), events, signingHash, ciphertext)
	if err != nil {
		if errors.Is(err, ErrConflict) {
			http.Error(w, "conflict", http.StatusConflict)
			return
		}
		if errors.Is(err, ErrAccessDenied) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		if errors.Is(err, ErrInvalidDestination) {
			http.Error(w, "invalid destinationUrl", http.StatusBadRequest)
			return
		}
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{
		"id":             id,
		"ownerScope":     req.OwnerScope,
		"destinationUrl": u.String(),
		"events":         events,
		"state":          "active",
		"revision":       1,
		"signingSecret":  signingSecret,
	})
}

func (h *Handler) HandleListWebhookEndpoints(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	var ownerScope *string
	if raw := strings.TrimSpace(r.URL.Query().Get("ownerScope")); raw != "" {
		if len(raw) > 128 {
			http.Error(w, "invalid ownerScope", http.StatusBadRequest)
			return
		}
		ownerScope = &raw
	}
	before, valid := parseOptionalPositiveInt64(r.URL.Query().Get("before"))
	if !valid {
		http.Error(w, "invalid before", http.StatusBadRequest)
		return
	}
	rows, err := h.reader.ListWebhookEndpoints(r.Context(), subject, ownerScope, before)
	if err != nil {
		if errors.Is(err, ErrAccessDenied) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	if rows == nil {
		rows = []WebhookEndpointRecord{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": rows})
}

func (h *Handler) HandleRevokeWebhookEndpoint(w http.ResponseWriter, r *http.Request, endpointID int64) {
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if h.writer == nil || endpointID < 1 {
		http.Error(w, "invalid request", http.StatusBadRequest)
		return
	}
	var req struct {
		Revision int64 `json:"revision"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&req); err != nil || req.Revision < 1 {
		http.Error(w, "invalid revision", http.StatusBadRequest)
		return
	}
	nextRev, err := h.writer.RevokeWebhookEndpoint(r.Context(), subject, endpointID, req.Revision)
	if err != nil {
		if errors.Is(err, ErrAccessDenied) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		if errors.Is(err, ErrConflict) {
			http.Error(w, "conflict", http.StatusConflict)
			return
		}
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"id": endpointID, "state": "disabled", "revision": nextRev})
}

// HandleConsumerOrders returns the Store projection for a scoped credential.
func (h *Handler) HandleConsumerOrders(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	token := bearerTokenFromRequest(r)
	if token == "" {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	cred, err := VerifyAPICredential(r.Context(), h.credentialLookup, token, "orders:read", h.now())
	if err != nil {
		if errors.Is(err, ErrInsufficientScope) {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	store, ok := integrationStoreScope(cred.OwnerScope)
	if !ok {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	if h.orders == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	items, err := h.orders.ReadIntegrationStoreOrders(r.Context(), store)
	if err != nil || !json.Valid(items) {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ownerScope": cred.OwnerScope,
		"scopes":     cred.Scopes,
		"items":      items,
	})
}

func integrationStoreScope(scope string) (int64, bool) {
	raw, ok := strings.CutPrefix(scope, "store:")
	if !ok || raw == "" {
		return 0, false
	}
	id, err := strconv.ParseInt(raw, 10, 64)
	return id, err == nil && id >= 1 && id <= 9007199254740991 && strconv.FormatInt(id, 10) == raw
}

func (h *Handler) HandleResolveManagementRequest(w http.ResponseWriter, r *http.Request, id uuid.UUID) {
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	var req struct {
		Kind    string `json:"kind"`
		Abandon bool   `json:"abandon"`
	}
	if h.writer == nil || id == uuid.Nil || json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&req) != nil ||
		(req.Kind != "credential" && req.Kind != "webhook") {
		http.Error(w, "invalid request", http.StatusBadRequest)
		return
	}
	result, err := h.writer.ResolveManagementRequest(r.Context(), subject, id, req.Kind, req.Abandon)
	if errors.Is(err, ErrAccessDenied) {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	if err != nil || !json.Valid(result) {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	writeJSON(w, http.StatusOK, result)
}
