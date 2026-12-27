package main

import (
	"encoding/json"
	"errors"
	"io"
	"mime"
	"net/http"
	"os"
	"path/filepath"
	"syscall"
)

type payout struct {
	Provider        string `json:"provider"`
	Reference       string `json:"reference"`
	WalletReference string `json:"walletReference"`
	OwnerSubject    string `json:"ownerSubject"`
	AmountMinor     int64  `json:"amountMinor"`
	Currency        string `json:"currency"`
	Status          string `json:"status"`
}

func (p payout) valid() bool {
	return validProvider(p.Provider) && validID(p.Reference) && validID(p.WalletReference) &&
		validID(p.OwnerSubject) && p.AmountMinor > 0 && p.AmountMinor <= 9007199254740991 &&
		currencyPattern.MatchString(p.Currency) && (p.Status == "pending" || p.Status == "confirmed" || p.Status == "failed")
}

// Decode exactly one object with each expected field present once.
func decodePayout(r io.Reader, withStatus bool) (payout, bool) {
	var p payout
	fields := map[string]any{
		"provider": &p.Provider, "reference": &p.Reference, "walletReference": &p.WalletReference,
		"ownerSubject": &p.OwnerSubject, "amountMinor": &p.AmountMinor, "currency": &p.Currency,
	}
	if withStatus {
		fields["status"] = &p.Status
	} else {
		p.Status = "pending"
	}
	dec := json.NewDecoder(r)
	token, err := dec.Token()
	if err != nil || token != json.Delim('{') {
		return p, false
	}
	seen := make(map[string]bool, len(fields))
	for dec.More() {
		key, err := dec.Token()
		name, ok := key.(string)
		dest, known := fields[name]
		if err != nil || !ok || !known || seen[name] || dec.Decode(dest) != nil {
			return p, false
		}
		seen[name] = true
	}
	token, err = dec.Token()
	return p, err == nil && token == json.Delim('}') && len(seen) == len(fields) &&
		dec.Decode(new(any)) == io.EOF && p.valid()
}

// A successful rename publishes the new state even if directory sync fails.
func writePayoutState(path string, payouts map[string]payout) (published bool, err error) {
	return writeState(path, payouts)
}

func writeState(path string, value any) (published bool, err error) {
	if !filepath.IsAbs(path) {
		return false, errors.New("absolute payout state path required")
	}
	dir := filepath.Dir(path)
	f, err := os.CreateTemp(dir, ".payouts-*")
	if err != nil {
		return false, err
	}
	tmp := f.Name()
	defer os.Remove(tmp)
	if err = json.NewEncoder(f).Encode(value); err == nil {
		err = f.Sync()
	}
	closeErr := f.Close()
	if err != nil {
		return false, err
	}
	if closeErr != nil {
		return false, closeErr
	}
	if err = os.Rename(tmp, path); err != nil {
		return false, err
	}
	d, err := os.Open(dir)
	if err != nil {
		return true, err
	}
	defer d.Close()
	return true, d.Sync()
}

// The process holds this lock until exit, preventing two simulators from
// replacing the same state file concurrently.
func lockPayoutState(path string) (*os.File, error) {
	if !filepath.IsAbs(path) {
		return nil, errors.New("absolute payout state path required")
	}
	f, err := os.OpenFile(path+".lock", os.O_CREATE|os.O_RDWR, 0600)
	if err != nil {
		return nil, err
	}
	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		f.Close()
		return nil, err
	}
	return f, nil
}

func loadPayoutState(path string) (map[string]payout, error) {
	if !filepath.IsAbs(path) {
		return nil, errors.New("absolute payout state path required")
	}
	info, err := os.Lstat(path)
	if errors.Is(err, os.ErrNotExist) {
		// Check that the state directory is writable before accepting requests.
		_, err = writePayoutState(path, map[string]payout{})
		if err != nil {
			return nil, err
		}
		return map[string]payout{}, nil
	}
	if err != nil || !info.Mode().IsRegular() || info.Size() > 16*1024*1024 {
		return nil, errors.New("invalid payout state file")
	}
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	dec := json.NewDecoder(f)
	dec.DisallowUnknownFields()
	var payouts map[string]payout
	if dec.Decode(&payouts) != nil || payouts == nil || len(payouts) > 10000 || dec.Decode(new(any)) != io.EOF {
		return nil, errors.New("invalid payout state")
	}
	for ref, p := range payouts {
		if ref != p.Reference || !p.valid() {
			return nil, errors.New("invalid payout record")
		}
	}
	return payouts, nil
}

func (s *simulator) payoutRequest(w http.ResponseWriter, r *http.Request) {
	admin := r.URL.Path == "/admin/payouts"
	token := s.payoutToken
	if admin {
		token = s.adminToken
	}
	if !authorized(r, token) {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	ref := r.PathValue("reference")
	if !admin && !validID(ref) {
		http.NotFound(w, r)
		return
	}
	if r.Method == http.MethodGet {
		s.mu.Lock()
		p, ok := s.payouts[ref]
		s.mu.Unlock()
		if !ok {
			http.NotFound(w, r)
			return
		}
		writeJSON(w, http.StatusOK, p)
		return
	}
	media, _, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if err != nil || media != "application/json" {
		http.Error(w, "invalid content type", http.StatusBadRequest)
		return
	}
	p, ok := decodePayout(http.MaxBytesReader(w, r.Body, 4096), admin)
	if !ok || (!admin && p.Reference != ref) || (admin && p.Status == "pending") {
		http.Error(w, "invalid payout", http.StatusBadRequest)
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.payouts == nil || s.payoutPath == "" {
		http.Error(w, "payout state unavailable", http.StatusServiceUnavailable)
		return
	}
	old, exists := s.payouts[p.Reference]
	if exists {
		candidate := p
		candidate.Status = old.Status
		if candidate != old || (admin && old.Status != "pending" && old.Status != p.Status) {
			http.Error(w, "conflicting payout", http.StatusConflict)
			return
		}
		if !admin || old.Status == p.Status {
			writeJSON(w, http.StatusOK, old)
			return
		}
	} else {
		if admin {
			http.NotFound(w, r)
			return
		}
		if len(s.payouts) >= 10000 {
			http.Error(w, "capacity", http.StatusServiceUnavailable)
			return
		}
	}
	next := make(map[string]payout, len(s.payouts)+1)
	for k, v := range s.payouts {
		next[k] = v
	}
	next[p.Reference] = p
	published, err := writePayoutState(s.payoutPath, next)
	if published {
		s.payouts = next
	}
	if err != nil {
		http.Error(w, "payout state unavailable", http.StatusServiceUnavailable)
		return
	}
	writeJSON(w, http.StatusOK, p)
}
