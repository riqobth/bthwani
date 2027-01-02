package identity

import (
	"io"
	"net/http"
	"regexp"

	"github.com/riqobth/bthwani/backend/internal/platform/observability"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var accountContextPattern = regexp.MustCompile(`^[a-f0-9]{64}$`)

// RevokeOtherAccountSessions forwards only the credential validated for the
// expected account. The provider preserves the session carried by that credential.
func (a Identity) RevokeOtherAccountSessions(w http.ResponseWriter, r *http.Request, _ httpapi.RevokeOtherAccountSessionsParams) {
	expected := r.Header.Values("X-Merchant-Context")
	if len(expected) != 1 || !accountContextPattern.MatchString(expected[0]) {
		httpapi.WriteError(w, 400)
		return
	}
	if _, ok := a.RequireSubject(w, r); !ok {
		return
	}
	request, err := http.NewRequestWithContext(r.Context(), http.MethodDelete, a.identityURL+"/sessions", nil)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	// RequireSubject has already rejected mixed or duplicate credentials.
	if token := r.Header.Get("X-Session-Token"); token != "" {
		request.Header.Set("X-Session-Token", token)
	} else if cookie, err := r.Cookie("ory_kratos_session"); err == nil {
		request.AddCookie(cookie)
	} else {
		httpapi.WriteError(w, 401)
		return
	}
	if origin := r.Header.Get("Origin"); origin != "" {
		request.Header.Set("Origin", origin)
	}
	response, err := observability.DoDependency(a.client, request, observability.IdentityProvider)
	if err != nil {
		// The command may have committed. Never replay it automatically.
		httpapi.WriteError(w, 503)
		return
	}
	defer response.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(response.Body, 4096))
	if response.StatusCode == http.StatusUnauthorized || response.StatusCode == http.StatusForbidden {
		httpapi.WriteError(w, 401)
		return
	}
	if response.StatusCode != http.StatusOK {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(http.StatusNoContent)
}
