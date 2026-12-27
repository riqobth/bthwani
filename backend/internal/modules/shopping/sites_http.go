package shopping

import (
	"encoding/json"
	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"net/http"
	"strconv"
	"strings"
)

func (s *Shopping) ListShoppingSites(w http.ResponseWriter, r *http.Request) {
	s.listSites(w, r, false)
}
func (s *Shopping) ListOperatorShoppingSites(w http.ResponseWriter, r *http.Request) {
	s.listSites(w, r, true)
}
func (s *Shopping) listSites(w http.ResponseWriter, r *http.Request, operator bool) {
	var subject any
	if operator {
		id, ok := s.handler.requireOperator(w, r)
		if !ok {
			return
		}
		subject = id
	}
	if s.handler.groups == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	data, err := s.handler.groups.ListSites(r.Context(), subject, operator)
	if err != nil {
		writeFailure(w, err)
		return
	}
	if data == nil {
		http.Error(w, "forbidden", http.StatusForbidden)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_, _ = w.Write(data)
}
func (s *Shopping) CreateOperatorShoppingSite(w http.ResponseWriter, r *http.Request) {
	s.saveSite(w, r, 0)
}
func (s *Shopping) UpdateOperatorShoppingSite(w http.ResponseWriter, r *http.Request, id int64) {
	s.saveSite(w, r, id)
}
func (s *Shopping) saveSite(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := s.handler.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	required := []string{"name", "domain", "active", "requestId"}
	if id != 0 {
		required = []string{"name", "domain", "active", "revision"}
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 4096, required, nil)
	if !ok {
		http.Error(w, "invalid site", 400)
		return
	}
	name, a := fields["name"].(string)
	domain, b := fields["domain"].(string)
	active, c := fields["active"].(bool)
	if !a || !b || !c || strings.TrimSpace(name) != name || strings.TrimSpace(domain) != domain {
		http.Error(w, "invalid site", 400)
		return
	}
	var key, revision any
	if id == 0 {
		raw, ok := fields["requestId"].(string)
		if !ok {
			http.Error(w, "invalid key", 400)
			return
		}
		k, e := uuid.Parse(raw)
		if e != nil || k == uuid.Nil || k.String() != raw {
			http.Error(w, "invalid key", 400)
			return
		}
		key = k
	} else {
		raw, ok := fields["revision"].(string)
		n, e := strconv.ParseInt(raw, 10, 64)
		if !ok || e != nil || n < 1 || strconv.FormatInt(n, 10) != raw {
			http.Error(w, "invalid revision", 400)
			return
		}
		revision = n
	}
	if s.handler.groups == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	data, err := s.handler.groups.SaveSite(r.Context(), subject, id, key, revision, name, domain, active)
	if err != nil {
		writeFailure(w, err)
		return
	}
	if data == nil {
		http.Error(w, "forbidden", 403)
		return
	}
	var status int
	if json.Unmarshal(data, &status) == nil && status >= 400 && status <= 499 {
		http.Error(w, http.StatusText(status), status)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_, _ = w.Write(data)
}
