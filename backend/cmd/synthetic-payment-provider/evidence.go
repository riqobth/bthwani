package main

import (
	"encoding/json"
	"errors"
	"io"
	"os"
	"path/filepath"
)

type evidenceState struct {
	Transfers map[string]transfer       `json:"transfers"`
	Ownership map[string]ownershipProof `json:"ownership"`
}

// The payout lock also protects this adjacent file for the process lifetime.
func loadEvidenceState(path string) (evidenceState, error) {
	empty := evidenceState{Transfers: make(map[string]transfer), Ownership: make(map[string]ownershipProof)}
	if !filepath.IsAbs(path) {
		return empty, errors.New("absolute evidence state path required")
	}
	info, err := os.Lstat(path)
	if errors.Is(err, os.ErrNotExist) {
		_, err = writeState(path, empty)
		return empty, err
	}
	if err != nil || !info.Mode().IsRegular() || info.Size() > 16*1024*1024 {
		return empty, errors.New("invalid evidence state file")
	}
	f, err := os.Open(path)
	if err != nil {
		return empty, err
	}
	defer f.Close()
	dec := json.NewDecoder(f)
	dec.DisallowUnknownFields()
	var state evidenceState
	if dec.Decode(&state) != nil || dec.Decode(new(any)) != io.EOF ||
		state.Transfers == nil || state.Ownership == nil ||
		len(state.Transfers) > 10000 || len(state.Ownership) > 10000 {
		return empty, errors.New("invalid evidence state")
	}
	for key, t := range state.Transfers {
		if !t.valid() || key != t.Provider+"/"+t.Reference {
			return empty, errors.New("invalid transfer record")
		}
	}
	proofs := make(map[string]bool, len(state.Ownership))
	for key, p := range state.Ownership {
		if !p.valid() || key != p.RequestID || proofs[p.ProofID] {
			return empty, errors.New("invalid ownership record")
		}
		proofs[p.ProofID] = true
	}
	return state, nil
}
