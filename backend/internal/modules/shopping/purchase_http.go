package shopping

import (
	"encoding/json"
	"net/http"
	"strings"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const maxSafeRevision = 9007199254740991

func (h *Handler) purchaseOperator(w http.ResponseWriter, r *http.Request, id int64) (uuid.UUID, bool) {
	if h.requireOperator == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return uuid.Nil, false
	}
	subject, ok := h.requireOperator(w, r)
	if !ok {
		return uuid.Nil, false
	}
	w.Header().Set("Cache-Control", "no-store")
	if !httpapi.ValidSafeID(id) {
		http.Error(w, "invalid request", http.StatusBadRequest)
		return uuid.Nil, false
	}
	return subject, true
}

func (h *Handler) HandleOperatorPurchase(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := h.purchaseOperator(w, r, id)
	if !ok {
		return
	}
	purchase, err := h.reader.OperatorPurchase(r.Context(), subject, id)
	if err == pgx.ErrNoRows {
		http.Error(w, "not found", http.StatusNotFound)
		return
	}
	if err != nil {
		writeFailure(w, err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(purchase)
}

func purchaseCommand(fields map[string]any) (int64, uuid.UUID, bool) {
	revision, ok := httpapi.ParseStrictInt64(fields["revision"], 1, maxSafeRevision-1)
	raw, valid := fields["commandId"].(string)
	if !ok || !valid {
		return 0, uuid.Nil, false
	}
	command, err := uuid.Parse(raw)
	return revision, command, err == nil && command != uuid.Nil && command.String() == raw
}

func (h *Handler) HandleBeginPurchase(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := h.purchaseOperator(w, r, id)
	if !ok {
		return
	}
	if h.writer == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 2048, []string{"revision", "commandId"}, nil)
	revision, command, valid := purchaseCommand(fields)
	if !ok || !valid {
		http.Error(w, "invalid purchase intent", http.StatusBadRequest)
		return
	}
	next, err := h.writer.BeginPurchase(r.Context(), subject, id, revision, command)
	if err != nil {
		writeFailure(w, err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(RequestResult{ID: id, State: StatePurchasing, Revision: next})
}

func optionalPurchaseText(fields map[string]any, key string, max int) (*string, bool) {
	value, exists := fields[key]
	if !exists {
		return nil, true
	}
	raw, ok := value.(string)
	if !ok {
		return nil, false
	}
	raw = strings.TrimSpace(raw)
	if raw == "" || utf8.RuneCountInString(raw) > max {
		return nil, false
	}
	return &raw, true
}

func (h *Handler) HandlePurchaseOutcome(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := h.purchaseOperator(w, r, id)
	if !ok {
		return
	}
	if h.writer == nil {
		http.Error(w, "unavailable", http.StatusServiceUnavailable)
		return
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 4096,
		[]string{"revision", "commandId", "outcome"}, []string{"externalRef", "diagnosticCode"})
	revision, command, valid := purchaseCommand(fields)
	outcome, _ := fields["outcome"].(string)
	ref, refOK := optionalPurchaseText(fields, "externalRef", 128)
	diagnostic, diagOK := optionalPurchaseText(fields, "diagnosticCode", 256)
	var state State
	switch PurchaseOutcome(outcome) {
	case OutcomeConfirmed:
		state = StatePurchased
		valid = valid && ref != nil
	case OutcomeFailed, OutcomeUnknown:
		if PurchaseOutcome(outcome) == OutcomeFailed {
			state = StateAccepted
		} else {
			state = StatePurchaseUnknown
		}
		valid = valid && ref == nil && diagnostic != nil
	default:
		valid = false
	}
	if !ok || !valid || !refOK || !diagOK {
		http.Error(w, "invalid purchase outcome", http.StatusBadRequest)
		return
	}
	next, err := h.writer.RecordPurchaseOutcome(r.Context(), subject, id, revision, command, PurchaseOutcome(outcome), ref, diagnostic)
	if err != nil {
		writeFailure(w, err)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(RequestResult{ID: id, State: state, Revision: next})
}
