package observability

import (
	"context"
	"encoding/json"
	"net/http"
	"time"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type Handler struct {
	history   *History
	subject   func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	authorize func(context.Context, uuid.UUID) (bool, error)
}

func NewHandler(history *History, subject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool),
	authorize func(context.Context, uuid.UUID) (bool, error)) *Handler {
	return &Handler{history: history, subject: subject, authorize: authorize}
}

func (h *Handler) ServeReport(w http.ResponseWriter, r *http.Request, minutes int) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := h.subject(w, r)
	if !ok {
		return
	}
	allowed, err := h.authorize(r.Context(), subject)
	if err != nil {
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return
	}
	if !allowed {
		httpapi.WriteError(w, http.StatusForbidden)
		return
	}
	if minutes != 1 && minutes != 5 && minutes != 15 && minutes != 1440 {
		httpapi.WriteError(w, http.StatusBadRequest)
		return
	}
	if h.history == nil {
		httpapi.WriteError(w, http.StatusServiceUnavailable)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(h.history.Report(time.Duration(minutes)*time.Minute, time.Now()))
}
