package identity

import (
	"context"
	"encoding/json"
	"net/http"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/identity/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const (
	maxSupportGrantTTLSeconds = 14400
	minSupportGrantTTLSeconds = 60
	maxSupportGrantScopeID    = int64(9007199254740991)
)

// SupportTempAccessStore executes scoped read-only temporary support grant operations.
type SupportTempAccessStore interface {
	Grant(ctx context.Context, subject, requestKey uuid.UUID, supportPersonID, targetPersonID int64, scopeKind string, scopeID int64, ttlSeconds int32, reason string) ([]byte, error)
	Revoke(ctx context.Context, subject uuid.UUID, grantID, expectedRevision int64, requestKey uuid.UUID, reason string) ([]byte, error)
	Verify(ctx context.Context, subject uuid.UUID, scopeKind string, scopeID int64) ([]byte, error)
	List(ctx context.Context, subject uuid.UUID) ([]byte, error)
}

type sqlSupportTempAccessStore struct {
	queries *queries.Queries
}

func (s sqlSupportTempAccessStore) Grant(ctx context.Context, subject, requestKey uuid.UUID, supportPersonID, targetPersonID int64, scopeKind string, scopeID int64, ttlSeconds int32, reason string) ([]byte, error) {
	return s.queries.GrantSupportTemporaryAccess(ctx, queries.GrantSupportTemporaryAccessParams{
		Subject:             pgtype.UUID{Bytes: subject, Valid: true},
		RequestKey:          pgtype.UUID{Bytes: requestKey, Valid: true},
		TargetSupportPerson: supportPersonID,
		TargetPerson:        targetPersonID,
		TargetScopeKind:     scopeKind,
		TargetScopeID:       scopeID,
		TtlSeconds:          ttlSeconds,
		GrantReason:         reason,
	})
}

func (s sqlSupportTempAccessStore) Revoke(ctx context.Context, subject uuid.UUID, grantID, expectedRevision int64, requestKey uuid.UUID, reason string) ([]byte, error) {
	return s.queries.RevokeSupportTemporaryAccess(ctx, queries.RevokeSupportTemporaryAccessParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		GrantID:          grantID,
		ExpectedRevision: expectedRevision,
		RequestKey:       pgtype.UUID{Bytes: requestKey, Valid: true},
		RevokeReason:     reason,
	})
}

func (s sqlSupportTempAccessStore) Verify(ctx context.Context, subject uuid.UUID, scopeKind string, scopeID int64) ([]byte, error) {
	return s.queries.VerifySupportTemporaryAccess(ctx, queries.VerifySupportTemporaryAccessParams{
		Subject:         pgtype.UUID{Bytes: subject, Valid: true},
		TargetScopeKind: scopeKind,
		TargetScopeID:   scopeID,
	})
}

func (s sqlSupportTempAccessStore) List(ctx context.Context, subject uuid.UUID) ([]byte, error) {
	return s.queries.ListSupportTemporaryAccess(ctx, pgtype.UUID{Bytes: subject, Valid: true})
}

// SupportTempAccessHandler exposes read-only temporary support grant HTTP endpoints.
type SupportTempAccessHandler struct {
	store          SupportTempAccessStore
	requireSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func NewSupportTempAccessHandler(store SupportTempAccessStore, requireSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *SupportTempAccessHandler {
	return &SupportTempAccessHandler{store: store, requireSubject: requireSubject}
}

// SupportTempAccessHandler returns the wired handler for OpenAPI ServerInterface delegation.
func (i *Identity) SupportTempAccessHandler() *SupportTempAccessHandler {
	return NewSupportTempAccessHandler(sqlSupportTempAccessStore{queries: i.queries}, i.RequireLinkedSubject)
}

func (i *Identity) RegisterSupportTempAccessRoutes(mux *http.ServeMux) {
	h := NewSupportTempAccessHandler(sqlSupportTempAccessStore{queries: i.queries}, i.RequireLinkedSubject)
	h.RegisterRoutes(mux)
}

func (h *SupportTempAccessHandler) RegisterRoutes(mux *http.ServeMux) {
	mux.HandleFunc("GET /identity/support-access", h.HandleList)
	mux.HandleFunc("POST /identity/support-access", h.HandleGrant)
	mux.HandleFunc("GET /identity/support-access/verify", h.HandleVerify)
	mux.HandleFunc("POST /identity/support-access/{id}/revoke", h.HandleRevoke)
}

func validSupportReason(s string) bool {
	return utf8.ValidString(s) && utf8.RuneCountInString(s) >= 1 && utf8.RuneCountInString(s) <= 240 &&
		strings.TrimSpace(s) == s && !strings.ContainsFunc(s, unicode.IsControl)
}

func validScopeKind(s string) bool {
	return s == "account" || s == "order" || s == "store"
}

func writeSupportTempAccessResult(w http.ResponseWriter, raw []byte, err error, statusOK int) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "403":
		httpapi.WriteError(w, 403)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var payload any
	if json.Unmarshal(raw, &payload) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, statusOK, payload)
}

func (h *SupportTempAccessHandler) HandleList(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireSubject(w, r)
	if !ok {
		return
	}
	raw, err := h.store.List(r.Context(), subject)
	writeSupportTempAccessResult(w, raw, err, http.StatusOK)
}

func (h *SupportTempAccessHandler) HandleVerify(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireSubject(w, r)
	if !ok {
		return
	}
	scopeKind := strings.TrimSpace(r.URL.Query().Get("scopeKind"))
	scopeID, err := strconv.ParseInt(strings.TrimSpace(r.URL.Query().Get("scopeId")), 10, 64)
	if !validScopeKind(scopeKind) || err != nil || scopeID < 1 || scopeID > maxSupportGrantScopeID {
		w.Header().Set("Cache-Control", "no-store")
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := h.store.Verify(r.Context(), subject, scopeKind, scopeID)
	writeSupportTempAccessResult(w, raw, err, http.StatusOK)
}

func (h *SupportTempAccessHandler) HandleGrant(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireSubject(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 4096,
		"requestId", "supportPersonId", "targetPersonId", "scopeKind", "scopeId", "ttlSeconds", "reason")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	reqID, rOK := httpapi.ParseCanonicalUUID(f["requestId"])
	supportID, sOK := httpapi.ParseStrictInt64(f["supportPersonId"], 1, maxSupportGrantScopeID)
	targetID, tOK := httpapi.ParseStrictInt64(f["targetPersonId"], 1, maxSupportGrantScopeID)
	scopeKind, skOK := f["scopeKind"].(string)
	scopeID, sidOK := httpapi.ParseStrictInt64(f["scopeId"], 1, maxSupportGrantScopeID)
	ttl, ttlOK := httpapi.ParseStrictInt64(f["ttlSeconds"], minSupportGrantTTLSeconds, maxSupportGrantTTLSeconds)
	reason, reasonOK := f["reason"].(string)
	if !rOK || !sOK || !tOK || !skOK || !validScopeKind(scopeKind) || !sidOK || !ttlOK || !reasonOK || !validSupportReason(reason) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := h.store.Grant(r.Context(), subject, reqID, supportID, targetID, scopeKind, scopeID, int32(ttl), reason)
	writeSupportTempAccessResult(w, raw, err, http.StatusCreated)
}

func (h *SupportTempAccessHandler) HandleRevoke(w http.ResponseWriter, r *http.Request) {
	subject, ok := h.requireSubject(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	grantID, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil || grantID < 1 || r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "expectedRevision", "reason")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	reqID, rOK := httpapi.ParseCanonicalUUID(f["requestId"])
	rev, revOK := httpapi.ParseStrictInt64(f["expectedRevision"], 1, maxSupportGrantScopeID)
	reason, reasonOK := f["reason"].(string)
	if !rOK || !revOK || !reasonOK || !validSupportReason(reason) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := h.store.Revoke(r.Context(), subject, grantID, rev, reqID, reason)
	writeSupportTempAccessResult(w, raw, err, http.StatusOK)
}
