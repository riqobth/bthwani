package identity

import (
	"crypto/tls"
	"encoding/json"
	"io"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
	openapi_types "github.com/oapi-codegen/runtime/types"
	"github.com/riqobth/bthwani/backend/internal/platform/observability"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type providerAccountSession struct {
	ID       string `json:"id"`
	Identity struct {
		ID string `json:"id"`
	} `json:"identity"`
	AuthenticatedAt time.Time `json:"authenticated_at"`
	ExpiresAt       time.Time `json:"expires_at"`
}

// scopedSession validates the account and returns a provider request carrying
// only the exact credential presented by the caller.
func (a Identity) scopedSession(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	expected := r.Header.Values("X-Merchant-Context")
	if len(expected) != 1 || !accountContextPattern.MatchString(expected[0]) {
		httpapi.WriteError(w, 400)
		return uuid.Nil, false
	}
	return a.RequireSubject(w, r)
}

func (a Identity) providerSessionRequest(r *http.Request, method, path string) (*http.Response, error) {
	req, err := http.NewRequestWithContext(r.Context(), method, a.identityURL+path, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Accept", "application/json")
	if token := r.Header.Get("X-Session-Token"); token != "" {
		req.Header.Set("X-Session-Token", token)
	} else if cookie, err := r.Cookie("ory_kratos_session"); err == nil {
		req.AddCookie(cookie)
	} else {
		return nil, err
	}
	if origin := r.Header.Get("Origin"); origin != "" {
		req.Header.Set("Origin", origin)
	}
	// Never forward credentials to a redirect destination or through a shared jar.
	client := *a.client
	client.Jar = nil
	client.CheckRedirect = func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }
	// Kratos completes browser logout with a state-changing GET. Do not let
	// the HTTP transport replay it after a reused connection fails.
	if strings.HasPrefix(path, "/self-service/logout?") {
		transport := client.Transport
		if transport == nil {
			transport = http.DefaultTransport
		}
		if base, ok := transport.(*http.Transport); ok {
			fresh := base.Clone()
			fresh.DisableKeepAlives = true
			fresh.ForceAttemptHTTP2 = false
			fresh.TLSNextProto = map[string]func(string, *tls.Conn) http.RoundTripper{}
			client.Transport = fresh
			defer fresh.CloseIdleConnections()
		}
	}
	return observability.DoDependency(&client, req, observability.IdentityProvider)
}

func decodeProviderSessionResponse(resp *http.Response, out any) bool {
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return false
	}
	data, err := io.ReadAll(io.LimitReader(resp.Body, (1<<20)+1))
	return err == nil && len(data) <= 1<<20 && json.Unmarshal(data, out) == nil
}

func (a Identity) currentProviderSession(w http.ResponseWriter, r *http.Request, subject uuid.UUID) (uuid.UUID, bool) {
	resp, err := a.providerSessionRequest(r, http.MethodGet, "/sessions/whoami")
	if err != nil {
		httpapi.WriteError(w, 503)
		return uuid.Nil, false
	}
	var row providerAccountSession
	if !decodeProviderSessionResponse(resp, &row) {
		httpapi.WriteError(w, 503)
		return uuid.Nil, false
	}
	id, e1 := uuid.Parse(row.ID)
	owner, e2 := uuid.Parse(row.Identity.ID)
	if e1 != nil || e2 != nil || id == uuid.Nil || owner != subject {
		httpapi.WriteError(w, 503)
		return uuid.Nil, false
	}
	return id, true
}

func (a Identity) ListAccountSessions(w http.ResponseWriter, r *http.Request, params httpapi.ListAccountSessionsParams) {
	subject, ok := a.scopedSession(w, r)
	if !ok {
		return
	}
	page := 1
	if params.Page != nil {
		page = *params.Page
	}
	if page < 1 || page > 200 {
		httpapi.WriteError(w, 400)
		return
	}
	current, ok := a.currentProviderSession(w, r, subject)
	if !ok {
		return
	}
	resp, err := a.providerSessionRequest(r, http.MethodGet, "/sessions?per_page=5&page="+strconv.Itoa(page))
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var rows []providerAccountSession
	if !decodeProviderSessionResponse(resp, &rows) || rows == nil || len(rows) > 5 {
		httpapi.WriteError(w, 503)
		return
	}
	result := httpapi.AccountSessionPage{Items: []httpapi.AccountSessionItem{}}
	seen := map[uuid.UUID]bool{}
	for _, row := range rows {
		id, e1 := uuid.Parse(row.ID)
		owner, e2 := uuid.Parse(row.Identity.ID)
		if e1 != nil || e2 != nil || id == uuid.Nil || owner != subject || seen[id] || row.AuthenticatedAt.IsZero() || row.ExpiresAt.IsZero() {
			httpapi.WriteError(w, 503)
			return
		}
		seen[id] = true
		if id != current {
			result.Items = append(result.Items, httpapi.AccountSessionItem{Id: id, AuthenticatedAt: row.AuthenticatedAt, ExpiresAt: row.ExpiresAt})
		}
	}
	if len(rows) == 5 {
		if page >= 200 {
			httpapi.WriteError(w, 503)
			return
		}
		next := strconv.Itoa(page + 1)
		result.Next = &next
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, result)
}

func (a Identity) RevokeAccountSession(w http.ResponseWriter, r *http.Request, id openapi_types.UUID, _ httpapi.RevokeAccountSessionParams) {
	subject, ok := a.scopedSession(w, r)
	if !ok {
		return
	}
	if id == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	current, ok := a.currentProviderSession(w, r, subject)
	if !ok {
		return
	}
	if id == current {
		httpapi.WriteError(w, 400)
		return
	}
	resp, err := a.providerSessionRequest(r, http.MethodDelete, "/sessions/"+id.String())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	defer resp.Body.Close()
	if resp.StatusCode == 401 || resp.StatusCode == 403 {
		httpapi.WriteError(w, 401)
		return
	}
	if resp.StatusCode == 404 {
		httpapi.WriteError(w, 404)
		return
	}
	if resp.StatusCode != 200 && resp.StatusCode != 204 {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(204)
}

// LogoutAccount completes a browser logout for the validated cookie only.
// The provider's cookie deletion attributes are preserved verbatim.
func (a Identity) LogoutAccount(w http.ResponseWriter, r *http.Request, _ httpapi.LogoutAccountParams) {
	_, ok := a.scopedSession(w, r)
	if !ok {
		return
	}
	if len(r.Header.Values("X-Session-Token")) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	flow, err := a.providerSessionRequest(r, http.MethodGet, "/self-service/logout/browser")
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var data struct {
		LogoutURL string `json:"logout_url"`
	}
	if !decodeProviderSessionResponse(flow, &data) {
		httpapi.WriteError(w, 503)
		return
	}
	target, err := url.Parse(data.LogoutURL)
	if err != nil || target.Path != "/self-service/logout" || target.User != nil || target.Fragment != "" {
		httpapi.WriteError(w, 503)
		return
	}
	q, err := url.ParseQuery(target.RawQuery)
	token := q.Get("token")
	if err != nil || len(q) != 1 || len(q["token"]) != 1 || len(token) == 0 || len(token) > 1024 {
		httpapi.WriteError(w, 503)
		return
	}
	response, err := a.providerSessionRequest(r, http.MethodGet, "/self-service/logout?"+q.Encode())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	defer response.Body.Close()
	if response.StatusCode != 200 && response.StatusCode != 204 && response.StatusCode != 302 && response.StatusCode != 303 {
		httpapi.WriteError(w, 503)
		return
	}
	var deletion []string
	for _, raw := range response.Header.Values("Set-Cookie") {
		cookie, err := http.ParseSetCookie(raw)
		if err == nil && cookie.Name == "ory_kratos_session" && (cookie.MaxAge < 0 || (!cookie.Expires.IsZero() && cookie.Expires.Before(time.Now()))) {
			deletion = append(deletion, raw)
		}
	}
	if len(deletion) == 0 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, raw := range deletion {
		w.Header().Add("Set-Cookie", raw)
	}
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(204)
}
