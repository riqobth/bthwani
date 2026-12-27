package main

import (
	"encoding/json"
	"io"
	"mime"
	"net/http"
	"regexp"
	"time"
)

type ownershipProof struct {
	RequestID       string `json:"requestId"`
	Provider        string `json:"provider"`
	WalletReference string `json:"walletReference"`
	OwnerSubject    string `json:"ownerSubject"`
	ProofID         string `json:"proofId"`
	Status          string `json:"status"`
	ExpiresAt       string `json:"expiresAt"`
}

// RFC 3339 with an explicit, valid offset and at most nanosecond precision.
var expiryPattern = regexp.MustCompile(`^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{1,9})?(Z|[+-]([01][0-9]|2[0-3]):[0-5][0-9])$`)

func (p ownershipProof) valid() bool {
	expires, err := time.Parse(time.RFC3339Nano, p.ExpiresAt)
	// Expired evidence is useful to test the consumer's expiry enforcement.
	return validID(p.RequestID) && validProvider(p.Provider) && validID(p.WalletReference) &&
		validID(p.OwnerSubject) && validID(p.ProofID) && (p.Status == "verified" || p.Status == "failed" || p.Status == "pending") &&
		expiryPattern.MatchString(p.ExpiresAt) && err == nil && expires.UTC().Year() >= 2020 && expires.UTC().Year() <= 2100
}

// Decode exactly one object, with every field present once and no unknown fields.
func decodeOwnership(r io.Reader) (ownershipProof, bool) {
	var p ownershipProof
	fields := map[string]*string{"requestId": &p.RequestID, "provider": &p.Provider,
		"walletReference": &p.WalletReference, "ownerSubject": &p.OwnerSubject, "proofId": &p.ProofID,
		"status": &p.Status, "expiresAt": &p.ExpiresAt}
	d := json.NewDecoder(r)
	token, err := d.Token()
	if err != nil || token != json.Delim('{') {
		return p, false
	}
	seen := make(map[string]bool, len(fields))
	for d.More() {
		key, err := d.Token()
		name, ok := key.(string)
		dest, known := fields[name]
		if err != nil || !ok || !known || seen[name] || d.Decode(dest) != nil {
			return p, false
		}
		seen[name] = true
	}
	token, err = d.Token()
	if err != nil || token != json.Delim('}') || len(seen) != len(fields) || d.Decode(new(any)) != io.EOF {
		return p, false
	}
	return p, p.valid()
}

func (s *simulator) seedOwnership(w http.ResponseWriter, r *http.Request) {
	if !authorized(r, s.adminToken) {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	media, _, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if err != nil || media != "application/json" {
		http.Error(w, "invalid content type", http.StatusBadRequest)
		return
	}
	p, ok := decodeOwnership(http.MaxBytesReader(w, r.Body, 4096))
	if !ok {
		http.Error(w, "invalid ownership proof", http.StatusBadRequest)
		return
	}
	s.mu.Lock()
	if s.ownership == nil {
		s.ownership = make(map[string]ownershipProof)
	}
	if old, exists := s.ownership[p.RequestID]; exists {
		if old == p {
			s.mu.Unlock()
			writeJSON(w, http.StatusOK, old)
			return
		}
		previousStatus := old.Status
		old.Status = p.Status
		if previousStatus != "pending" || p.Status == "pending" || old != p {
			s.mu.Unlock()
			http.Error(w, "conflicting ownership proof", http.StatusConflict)
			return
		}
	} else {
		if len(s.ownership) >= 10000 {
			s.mu.Unlock()
			http.Error(w, "capacity", http.StatusServiceUnavailable)
			return
		}
		for _, old := range s.ownership {
			if old.ProofID == p.ProofID {
				s.mu.Unlock()
				http.Error(w, "conflicting proof id", http.StatusConflict)
				return
			}
		}
	}
	next := make(map[string]ownershipProof, len(s.ownership)+1)
	for k, v := range s.ownership {
		next[k] = v
	}
	next[p.RequestID] = p
	published, err := writeState(s.evidencePath, evidenceState{Transfers: s.transfers, Ownership: next})
	if published {
		s.ownership = next
	}
	s.mu.Unlock()
	if err != nil {
		http.Error(w, "evidence state unavailable", http.StatusServiceUnavailable)
		return
	}
	writeJSON(w, http.StatusOK, p)
}

func (s *simulator) readOwnership(w http.ResponseWriter, r *http.Request) {
	if !authorized(r, s.readToken) {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	id := r.PathValue("requestId")
	if !validID(id) {
		http.NotFound(w, r)
		return
	}
	s.mu.Lock()
	p, ok := s.ownership[id]
	s.mu.Unlock()
	if !ok {
		http.NotFound(w, r)
		return
	}
	writeJSON(w, http.StatusOK, p)
}
