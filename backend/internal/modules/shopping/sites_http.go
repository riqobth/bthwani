package shopping

import (
	"context"
	"encoding/json"
	"net/http"
	"strconv"
	"strings"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// SiteStore owns public and authorized site reads and revisioned publication.
type SiteStore interface {
	ListPublicSites(context.Context) ([]byte, error)
	ListOperatorSites(context.Context, uuid.UUID) ([]byte, error)
	CreateSite(context.Context, uuid.UUID, uuid.UUID, string, string, bool) ([]byte, error)
	UpdateSite(context.Context, uuid.UUID, int64, int64, string, string, bool) ([]byte, error)
}

func (s *Shopping) ListShoppingSites(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	if s.handler.sites == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	data, err := s.handler.sites.ListPublicSites(r.Context())
	writeSites(w, data, err)
}

func (s *Shopping) ListOperatorShoppingSites(w http.ResponseWriter, r *http.Request) {
	subject, ok := s.handler.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if s.handler.sites == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	data, err := s.handler.sites.ListOperatorSites(r.Context(), subject)
	writeSites(w, data, err)
}

func (s *Shopping) CreateOperatorShoppingSite(w http.ResponseWriter, r *http.Request) {
	s.saveSite(w, r, nil)
}

func (s *Shopping) UpdateOperatorShoppingSite(w http.ResponseWriter, r *http.Request, id int64) {
	s.saveSite(w, r, &id)
}

func (s *Shopping) saveSite(w http.ResponseWriter, r *http.Request, id *int64) {
	subject, ok := s.handler.requireOperator(w, r)
	if !ok {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if id != nil && *id < 1 {
		http.Error(w, "invalid site", http.StatusBadRequest)
		return
	}
	required := []string{"name", "domain", "active", "requestId"}
	if id != nil {
		required = []string{"name", "domain", "active", "revision"}
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 4096, required, nil)
	if !ok {
		http.Error(w, "invalid site", http.StatusBadRequest)
		return
	}
	name, a := fields["name"].(string)
	domain, b := fields["domain"].(string)
	active, c := fields["active"].(bool)
	if !a || !b || !c || strings.TrimSpace(name) != name || strings.TrimSpace(domain) != domain {
		http.Error(w, "invalid site", http.StatusBadRequest)
		return
	}
	var key uuid.UUID
	var revision int64
	if id == nil {
		key, ok = httpapi.ParseCanonicalUUID(fields["requestId"])
		if !ok {
			http.Error(w, "invalid key", http.StatusBadRequest)
			return
		}
	} else {
		raw, isString := fields["revision"].(string)
		n, err := strconv.ParseInt(raw, 10, 64)
		if !isString || err != nil || n < 1 || strconv.FormatInt(n, 10) != raw {
			http.Error(w, "invalid revision", http.StatusBadRequest)
			return
		}
		revision = n
	}
	if s.handler.sites == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	var data []byte
	var err error
	if id == nil {
		data, err = s.handler.sites.CreateSite(r.Context(), subject, key, name, domain, active)
	} else {
		data, err = s.handler.sites.UpdateSite(r.Context(), subject, *id, revision, name, domain, active)
	}
	writeSites(w, data, err)
}

func writeSites(w http.ResponseWriter, data []byte, err error) {
	if err != nil {
		writeFailure(w, err)
		return
	}
	if data == nil {
		http.Error(w, "forbidden", http.StatusForbidden)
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
