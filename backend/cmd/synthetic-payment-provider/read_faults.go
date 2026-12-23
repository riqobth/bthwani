package main

import (
	"encoding/json"
	"io"
	"net/http"
)

type readFault struct {
	Provider    string `json:"provider"`
	Reference   string `json:"reference"`
	DelayMillis int    `json:"delayMillis"`
	Unavailable bool   `json:"unavailable"`
}

// setReadFault schedules one failure for an existing synthetic transfer.
// The read consumes the fault atomically, even if the caller disconnects.
func (s *simulator) setReadFault(w http.ResponseWriter, r *http.Request) {
	if !authorized(r, s.adminToken) {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, 4096)
	decoder := json.NewDecoder(r.Body)
	decoder.DisallowUnknownFields()
	var fault readFault
	if decoder.Decode(&fault) != nil || decoder.Decode(new(any)) != io.EOF ||
		!validProvider(fault.Provider) || !validID(fault.Reference) ||
		fault.DelayMillis < 0 || fault.DelayMillis > 2000 || (!fault.Unavailable && fault.DelayMillis == 0) {
		http.Error(w, "invalid fault", http.StatusBadRequest)
		return
	}
	key := fault.Provider + "/" + fault.Reference
	s.mu.Lock()
	defer s.mu.Unlock()
	if _, ok := s.transfers[key]; !ok {
		http.NotFound(w, r)
		return
	}
	if _, ok := s.readFaults[key]; ok {
		http.Error(w, "fault already scheduled", http.StatusConflict)
		return
	}
	if s.readFaults == nil {
		s.readFaults = make(map[string]readFault)
	}
	s.readFaults[key] = fault
	writeJSON(w, http.StatusOK, fault)
}
