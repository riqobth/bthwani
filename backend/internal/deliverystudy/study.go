package deliverystudy

import (
	"encoding/json"
	"io"
	"net/http"
	"sync"
	"time"

	"github.com/google/uuid"
)

// Plan represents a synthetic delivery-subscription feasibility plan.
type Plan struct {
	ID         string `json:"id"`
	Name       string `json:"name"`
	Price      int    `json:"price"`
	Deliveries int    `json:"deliveries"`
	Days       int    `json:"days"`
	Minimum    int    `json:"minimum"`
	Published  bool   `json:"published"`
	Revision   int    `json:"revision"`
}

// Subscription represents a synthetic in-memory subscription for feasibility review.
type Subscription struct {
	Plan      Plan      `json:"plan"`
	Started   time.Time `json:"started"`
	Ends      time.Time `json:"ends"`
	Cancelled bool      `json:"cancelled"`
}

// Study serves the local-only delivery-subscription feasibility simulation.
// It has no payment, fulfillment or production entitlement effects and resets on restart.
type Study struct {
	mu            sync.Mutex
	plans         []Plan
	subscriptions map[int64]Subscription
	now           func() time.Time
}

// Identity provides scoped identity checks required by the study routes.
type Identity interface {
	RequirePersonID(http.ResponseWriter, *http.Request) (int64, bool)
	RequireOperator(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	RequireLinkedSubject(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New() *Study {
	return &Study{plans: []Plan{
		{"basic", "الباقة الأساسية", 1200, 4, 30, 0, true, 1},
		{"plus", "باقة بلس", 1800, 6, 30, 2000, true, 1},
		{"gold", "الباقة الذهبية", 3000, 12, 90, 2000, true, 1},
	}, subscriptions: make(map[int64]Subscription), now: time.Now}
}

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}

func decodeJSON(w http.ResponseWriter, r *http.Request, v any) bool {
	r.Body = http.MaxBytesReader(w, r.Body, 4096)
	d := json.NewDecoder(r.Body)
	d.DisallowUnknownFields()
	if d.Decode(v) != nil || d.Decode(&struct{}{}) != io.EOF {
		writeJSON(w, 400, map[string]string{"error": "invalid_input"})
		return false
	}
	return true
}

func (s *Study) Register(m *http.ServeMux, identity Identity) {
	m.HandleFunc("GET /development/delivery-study", func(w http.ResponseWriter, r *http.Request) {
		if _, ok := identity.RequireLinkedSubject(w, r); !ok {
			return
		}
		s.mu.Lock()
		defer s.mu.Unlock()
		plans := make([]Plan, 0, len(s.plans))
		for _, p := range s.plans {
			if p.Published {
				plans = append(plans, p)
			}
		}
		writeJSON(w, 200, plans)
	})
	m.HandleFunc("GET /development/delivery-study/operator", func(w http.ResponseWriter, r *http.Request) {
		if _, ok := identity.RequireOperator(w, r); !ok {
			return
		}
		s.mu.Lock()
		defer s.mu.Unlock()
		writeJSON(w, 200, s.plans)
	})
	m.HandleFunc("PUT /development/delivery-study/operator/{id}", func(w http.ResponseWriter, r *http.Request) {
		if _, ok := identity.RequireOperator(w, r); !ok {
			return
		}
		var input struct {
			Price      int  `json:"price"`
			Deliveries int  `json:"deliveries"`
			Days       int  `json:"days"`
			Minimum    int  `json:"minimum"`
			Published  bool `json:"published"`
			Revision   int  `json:"revision"`
		}
		if !decodeJSON(w, r, &input) {
			return
		}
		if input.Price < 0 || input.Price > 1000000 || input.Deliveries < 1 || input.Deliveries > 1000 || input.Days < 1 || input.Days > 365 || input.Minimum < 0 || input.Minimum > 1000000 {
			writeJSON(w, 400, map[string]string{"error": "invalid_terms"})
			return
		}
		s.mu.Lock()
		defer s.mu.Unlock()
		for i, p := range s.plans {
			if p.ID == r.PathValue("id") {
				if p.Revision != input.Revision {
					writeJSON(w, 409, map[string]string{"error": "revision_conflict"})
					return
				}
				p.Price = input.Price
				p.Deliveries = input.Deliveries
				p.Days = input.Days
				p.Minimum = input.Minimum
				p.Published = input.Published
				p.Revision++
				s.plans[i] = p
				writeJSON(w, 200, p)
				return
			}
		}
		writeJSON(w, 404, map[string]string{"error": "not_found"})
	})
	m.HandleFunc("GET /development/delivery-study/subscription", func(w http.ResponseWriter, r *http.Request) {
		person, ok := identity.RequirePersonID(w, r)
		if !ok {
			return
		}
		s.mu.Lock()
		defer s.mu.Unlock()
		sub, exists := s.subscriptions[person]
		if !exists || !s.now().Before(sub.Ends) {
			writeJSON(w, 200, nil)
			return
		}
		writeJSON(w, 200, sub)
	})
	m.HandleFunc("POST /development/delivery-study/subscription", func(w http.ResponseWriter, r *http.Request) {
		person, ok := identity.RequirePersonID(w, r)
		if !ok {
			return
		}
		var input struct {
			PlanID   string `json:"planId"`
			Revision int    `json:"revision"`
			Consent  bool   `json:"consent"`
		}
		if !decodeJSON(w, r, &input) {
			return
		}
		if !input.Consent {
			writeJSON(w, 400, map[string]string{"error": "consent_required"})
			return
		}
		s.mu.Lock()
		defer s.mu.Unlock()
		now := s.now()
		if sub, exists := s.subscriptions[person]; exists && now.Before(sub.Ends) {
			if sub.Plan.ID == input.PlanID && sub.Plan.Revision == input.Revision && !sub.Cancelled {
				writeJSON(w, 200, sub)
				return
			}
			writeJSON(w, 409, map[string]string{"error": "active_subscription"})
			return
		}
		for _, p := range s.plans {
			if p.ID == input.PlanID && p.Published {
				if p.Revision != input.Revision {
					writeJSON(w, 409, map[string]string{"error": "revision_conflict"})
					return
				}
				sub := Subscription{Plan: p, Started: now, Ends: now.AddDate(0, 0, p.Days)}
				s.subscriptions[person] = sub
				writeJSON(w, 200, sub)
				return
			}
		}
		writeJSON(w, 404, map[string]string{"error": "plan_unavailable"})
	})
	m.HandleFunc("POST /development/delivery-study/cancel", func(w http.ResponseWriter, r *http.Request) {
		person, ok := identity.RequirePersonID(w, r)
		if !ok {
			return
		}
		s.mu.Lock()
		defer s.mu.Unlock()
		sub, exists := s.subscriptions[person]
		if !exists || !s.now().Before(sub.Ends) {
			writeJSON(w, 409, map[string]string{"error": "no_active_subscription"})
			return
		}
		sub.Cancelled = true
		s.subscriptions[person] = sub
		writeJSON(w, 200, sub)
	})
}
