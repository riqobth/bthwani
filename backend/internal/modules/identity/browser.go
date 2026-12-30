package identity

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httputil"
	"net/url"
	"strconv"

	"github.com/riqobth/bthwani/backend/internal/transport/browser"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type sessionIdentity struct {
	ID string `json:"id"`
}

type browserSession struct {
	ID              string          `json:"id"`
	Identity        sessionIdentity `json:"identity"`
	AuthenticatedAt string          `json:"authenticated_at,omitempty"`
	ExpiresAt       string          `json:"expires_at,omitempty"`
}

// RegisterBrowserRoutes connects the browser's identity flows to the provider.
// Product session mutations still go through the owning identity operations.
func (a *Identity) RegisterBrowserRoutes(mux *http.ServeMux, product http.Handler, origins browser.Origins) error {
	target, err := url.Parse(a.identityURL)
	if err != nil || target.Scheme == "" || target.Host == "" {
		return errors.New("invalid identity provider origin")
	}
	proxy := &httputil.ReverseProxy{
		Transport: a.client.Transport,
		Rewrite: func(r *httputil.ProxyRequest) {
			r.SetURL(target)
			r.SetXForwarded()
		},
		ErrorHandler: func(w http.ResponseWriter, _ *http.Request, _ error) { httpapi.WriteError(w, 503) },
		ModifyResponse: func(r *http.Response) error {
			r.Header.Set("Cache-Control", "no-store")
			return minimizeBrowserSession(r)
		},
	}
	browserProxy := func(w http.ResponseWriter, r *http.Request) {
		if len(r.Header.Values("X-Session-Token")) != 0 {
			httpapi.WriteError(w, 401)
			return
		}
		if r.Method != http.MethodGet && !origins.RequestAllowed(r) {
			httpapi.WriteError(w, 403)
			return
		}
		proxy.ServeHTTP(w, r)
	}
	scopedMutation := func(w http.ResponseWriter, r *http.Request) {
		if len(r.Header.Values("X-Session-Token")) == 0 && !origins.RequestAllowed(r) {
			httpapi.WriteError(w, 403)
			return
		}
		product.ServeHTTP(w, r)
	}
	mux.HandleFunc("POST /me/sessions/revoke-others", scopedMutation)
	mux.HandleFunc("DELETE /me/sessions/{id}", scopedMutation)
	mux.HandleFunc("POST /me/logout", scopedMutation)
	mux.HandleFunc("DELETE /sessions/{id}", func(w http.ResponseWriter, r *http.Request) {
		if _, ok := httpapi.ParseNonNilUUID(r.PathValue("id")); !ok {
			httpapi.WriteError(w, 400)
			return
		}
		browserProxy(w, r)
	})
	for _, route := range []string{
		"GET /sessions", "GET /sessions/whoami", "DELETE /sessions",
		"GET /self-service/login/browser", "POST /self-service/login",
		"GET /self-service/registration/browser", "POST /self-service/registration",
		"GET /self-service/settings/browser", "GET /self-service/settings/flows", "POST /self-service/settings",
		"GET /self-service/recovery/browser", "GET /self-service/recovery/flows", "POST /self-service/recovery",
		"GET /self-service/verification/browser", "GET /self-service/verification/flows", "POST /self-service/verification",
		"GET /self-service/logout/browser", "GET /self-service/logout",
	} {
		mux.HandleFunc(route, browserProxy)
	}
	return nil
}

// Only account-security fields may leave the provider through the browser proxy.
func minimizeBrowserSession(r *http.Response) error {
	if r.StatusCode != http.StatusOK || r.Request.Method != http.MethodGet ||
		(r.Request.URL.Path != "/sessions" && r.Request.URL.Path != "/sessions/whoami") {
		return nil
	}
	defer r.Body.Close()
	raw, err := io.ReadAll(io.LimitReader(r.Body, (1<<20)+1))
	if err != nil || len(raw) > 1<<20 {
		return errors.New("invalid session response")
	}
	var value any
	if r.Request.URL.Path == "/sessions" {
		var rows []browserSession
		if err = json.Unmarshal(raw, &rows); err != nil || len(rows) > 100 {
			return errors.New("invalid session list")
		}
		value = rows
	} else {
		var row browserSession
		if err = json.Unmarshal(raw, &row); err != nil {
			return errors.New("invalid session")
		}
		value = struct {
			ID       string          `json:"id"`
			Identity sessionIdentity `json:"identity"`
		}{row.ID, row.Identity}
	}
	body, err := json.Marshal(value)
	if err != nil {
		return err
	}
	r.Body = io.NopCloser(bytes.NewReader(body))
	r.ContentLength = int64(len(body))
	r.Header.Set("Content-Length", strconv.Itoa(len(body)))
	r.Header.Set("Content-Type", "application/json")
	r.Header.Del("ETag")
	r.Header.Del("Link")
	return nil
}
