package identity

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/platform/observability"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type session struct {
	Active    bool      `json:"active"`
	ExpiresAt time.Time `json:"expires_at"`
	Identity  struct {
		ID     string `json:"id"`
		State  string `json:"state"`
		Traits struct {
			Email string `json:"email"`
		} `json:"traits"`
		VerifiableAddresses []struct {
			Value    string `json:"value"`
			Via      string `json:"via"`
			Status   string `json:"status"`
			Verified bool   `json:"verified"`
		} `json:"verifiable_addresses"`
	} `json:"identity"`
}

func (s session) hasVerifiedEmail() bool {
	for _, address := range s.Identity.VerifiableAddresses {
		if s.Identity.Traits.Email != "" && address.Value == s.Identity.Traits.Email &&
			address.Via == "email" && address.Status == "completed" && address.Verified {
			return true
		}
	}
	return false
}

// RequireSubject validates the provider session, not product-role admission.
func (a Identity) RequireSubject(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	return a.requireSubject(w, r, false)
}

func (a Identity) requireSubject(w http.ResponseWriter, r *http.Request, verified bool) (uuid.UUID, bool) {
	tokens := r.Header.Values("X-Session-Token")
	cookies := r.CookiesNamed("ory_kratos_session")
	validNative := len(tokens) == 1 && len(cookies) == 0 && len(tokens[0]) > 0 && len(tokens[0]) <= 4096 && !strings.ContainsAny(tokens[0], ", \t")
	validBrowser := len(tokens) == 0 && len(cookies) == 1 && len(cookies[0].Value) > 0 && len(cookies[0].Value) <= 8192
	if !validNative && !validBrowser {
		httpapi.WriteError(w, 401)
		return uuid.Nil, false
	}
	ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, "GET", a.identityURL+"/sessions/whoami", nil)
	if err != nil {
		httpapi.WriteError(w, 503)
		return uuid.Nil, false
	}
	if validNative {
		req.Header.Set("X-Session-Token", tokens[0])
	} else {
		req.AddCookie(cookies[0])
	}
	res, err := observability.DoDependency(a.client, req, observability.IdentityProvider)
	if err != nil {
		httpapi.WriteError(w, 503)
		return uuid.Nil, false
	}
	defer res.Body.Close()
	if res.StatusCode == 401 || res.StatusCode == 403 {
		httpapi.WriteError(w, 401)
		return uuid.Nil, false
	}
	if res.StatusCode != 200 {
		httpapi.WriteError(w, 503)
		return uuid.Nil, false
	}
	var s session
	if json.NewDecoder(http.MaxBytesReader(w, res.Body, 1<<20)).Decode(&s) != nil {
		httpapi.WriteError(w, 503)
		return uuid.Nil, false
	}
	id, err := uuid.Parse(s.Identity.ID)
	if err != nil || id == uuid.Nil || !s.Active || s.Identity.State != "active" || !s.ExpiresAt.After(time.Now()) {
		httpapi.WriteError(w, 401)
		return uuid.Nil, false
	}
	if verified && !s.hasVerifiedEmail() {
		httpapi.WriteError(w, 403)
		return uuid.Nil, false
	}
	// Scope the client’s in-memory retry to this validated identity. This
	// value is never used to establish identity or grant permissions.
	scope := fmt.Sprintf("%x", sha256.Sum256([]byte("merchant-draft:"+id.String())))
	if expected := r.Header.Values("X-Merchant-Context"); len(expected) > 0 && (len(expected) != 1 || expected[0] != scope) {
		httpapi.WriteError(w, 403)
		return uuid.Nil, false
	}
	if r.Method == http.MethodGet && (r.URL.Path == "/stores" || r.URL.Path == "/me" || r.URL.Path == "/me/store-workspaces") {
		w.Header().Set("X-Merchant-Context", scope)
	}
	return id, true
}
func (a Identity) RequirePersonID(w http.ResponseWriter, r *http.Request) (int64, bool) {
	id, ok := a.RequireSubject(w, r)
	if !ok {
		return 0, false
	}
	return a.RequireLinkedPersonID(w, r, id)
}

// RequireLinkedPersonID resolves a previously authenticated subject to a product person.
func (a Identity) RequireLinkedPersonID(w http.ResponseWriter, r *http.Request, id uuid.UUID) (int64, bool) {
	person, err := a.queries.GetLinkedPersonID(r.Context(), pgtype.UUID{Bytes: id, Valid: true})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 403)
		return 0, false
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return 0, false
	}
	return person, true
}

// RequireLinkedSubject verifies a session and person linkage, not Store ownership or another role.
func (a Identity) RequireLinkedSubject(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	subject, ok := a.RequireSubject(w, r)
	if !ok {
		return uuid.Nil, false
	}
	if _, linked := a.RequireLinkedPersonID(w, r, subject); !linked {
		return uuid.Nil, false
	}
	return subject, true
}

// RequireVerifiedLinkedSubject additionally requires current provider verification.
func (a Identity) RequireVerifiedLinkedSubject(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	subject, ok := a.requireSubject(w, r, true)
	if !ok {
		return uuid.Nil, false
	}
	if _, linked := a.RequireLinkedPersonID(w, r, subject); !linked {
		return uuid.Nil, false
	}
	return subject, true
}

func (a Identity) RequireOperator(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	subject, ok := a.RequireSubject(w, r)
	if !ok {
		return uuid.Nil, false
	}
	active, err := a.queries.IsActiveOperator(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return uuid.Nil, false
	}
	if !active {
		httpapi.WriteError(w, 403)
		return uuid.Nil, false
	}
	return subject, true
}
