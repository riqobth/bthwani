package delivery

import (
	"bytes"
	"encoding/json"
	"net/http"
	"slices"
	"sync"
	"time"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// Identity provides the existing account and operator authorization checks.
type Identity interface {
	RequirePersonID(http.ResponseWriter, *http.Request) (int64, bool)
	RequireOperator(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	RequireLinkedSubject(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

// Study is synthetic, local to the development API, and resets on restart.
// It has no payment, fulfillment, or production entitlement effects.
type Study struct {
	mu            sync.Mutex
	identity      Identity
	plans         []httpapi.DeliveryStudyPlan
	subscriptions map[int64]subscription
	wheelBudget   int32
	wheelSpent    int32
	wheelDraws    map[int64]int32
	now           func() time.Time
}

var studyStores = []httpapi.DeliveryStudyStore{
	{Id: "restaurant-1", Name: "مطعم تجريبي ١"},
	{Id: "restaurant-2", Name: "مطعم تجريبي ٢"},
	{Id: "store-1", Name: "متجر تجريبي ١"},
}

func New(identity Identity) *Study {
	stores := make([]string, 0, len(studyStores))
	for _, store := range studyStores {
		stores = append(stores, store.Id)
	}
	return &Study{identity: identity, plans: []httpapi.DeliveryStudyPlan{
		{Id: "basic", Name: "الباقة الأساسية", Price: 1200, Deliveries: 4, Days: 30, Minimum: 0, Fee: 400, Cost: 250, StoreIds: slices.Clone(stores), Published: true, Revision: 1},
		{Id: "plus", Name: "باقة بلس", Price: 1800, Deliveries: 6, Days: 30, Minimum: 2000, Fee: 400, Cost: 250, StoreIds: slices.Clone(stores), Published: true, Revision: 1},
		{Id: "gold", Name: "الباقة الذهبية", Price: 3000, Deliveries: 12, Days: 90, Minimum: 2000, Fee: 400, Cost: 250, StoreIds: slices.Clone(stores), Published: true, Revision: 1},
	}, subscriptions: make(map[int64]subscription), wheelBudget: 3000, wheelDraws: make(map[int64]int32), now: func() time.Time { return time.Now().UTC() }}
}

func decode[T any](w http.ResponseWriter, r *http.Request, required []string) (T, bool) {
	var value T
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return value, false
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 256*1024, required...)
	if !ok {
		httpapi.WriteError(w, 400)
		return value, false
	}
	// Nested actions require both fields even when the day is zero.
	if actions, present := fields["actions"].([]any); present {
		for _, action := range actions {
			fields, valid := action.(map[string]any)
			if !valid || fields["kind"] == nil || fields["day"] == nil {
				httpapi.WriteError(w, 400)
				return value, false
			}
			for _, v := range fields {
				if v == nil {
					httpapi.WriteError(w, 400)
					return value, false
				}
			}
		}
	}
	raw, err := json.Marshal(fields)
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	if err != nil || decoder.Decode(&value) != nil {
		httpapi.WriteError(w, 400)
		return value, false
	}
	return value, true
}

func (s *Study) ListDeliveryStudyStores(w http.ResponseWriter, r *http.Request) {
	if _, ok := s.identity.RequireLinkedSubject(w, r); !ok {
		return
	}
	httpapi.WriteJSON(w, 200, studyStores)
}

func (s *Study) find(id string) (httpapi.DeliveryStudyPlan, bool) {
	for _, p := range s.plans {
		if p.Id == id {
			return copyPlan(p), true
		}
	}
	return httpapi.DeliveryStudyPlan{}, false
}

func (s *Study) ListDeliveryStudyPlans(w http.ResponseWriter, r *http.Request) {
	if _, ok := s.identity.RequireLinkedSubject(w, r); !ok {
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	plans := make([]httpapi.DeliveryStudyOffer, 0, len(s.plans))
	for _, p := range s.plans {
		if p.Published {
			plans = append(plans, offer(p))
		}
	}
	httpapi.WriteJSON(w, 200, plans)
}

func (s *Study) ListOperatorDeliveryStudyPlans(w http.ResponseWriter, r *http.Request) {
	if _, ok := s.identity.RequireOperator(w, r); !ok {
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	httpapi.WriteJSON(w, 200, s.plans)
}

func (s *Study) UpdateDeliveryStudyPlan(w http.ResponseWriter, r *http.Request, id string) {
	if _, ok := s.identity.RequireOperator(w, r); !ok {
		return
	}
	input, ok := decode[httpapi.DeliveryStudyPlanUpdate](w, r,
		[]string{"price", "deliveries", "days", "minimum", "fee", "cost", "storeIds", "published", "revision"})
	if !ok {
		return
	}
	seen := make(map[string]bool)
	if !studyKey.MatchString(id) || input.Price < 0 || input.Price > 1000000 || input.Deliveries < 1 || input.Deliveries > 1000 ||
		input.Days < 1 || input.Days > 365 || input.Minimum < 0 || input.Minimum > 1000000 ||
		input.Fee < 0 || input.Fee > 1000000 || input.Cost < 0 || input.Cost > 1000000 ||
		len(input.StoreIds) < 1 || len(input.StoreIds) > len(studyStores) || input.Revision < 1 || input.Revision >= 2147483647 {
		httpapi.WriteError(w, 400)
		return
	}
	for _, store := range input.StoreIds {
		if !slices.ContainsFunc(studyStores, func(s httpapi.DeliveryStudyStore) bool { return s.Id == store }) || seen[store] {
			httpapi.WriteError(w, 400)
			return
		}
		seen[store] = true
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	for i, p := range s.plans {
		if p.Id != id {
			continue
		}
		if p.Revision != input.Revision {
			httpapi.WriteError(w, 409)
			return
		}
		p.Price, p.Deliveries, p.Days, p.Minimum = input.Price, input.Deliveries, input.Days, input.Minimum
		p.Fee, p.Cost, p.StoreIds, p.Published = input.Fee, input.Cost, slices.Clone(input.StoreIds), input.Published
		p.Revision++
		s.plans[i] = p
		httpapi.WriteJSON(w, 200, p)
		return
	}
	httpapi.WriteError(w, 404)
}

func (s *Study) GetDeliveryStudySubscription(w http.ResponseWriter, r *http.Request) {
	person, ok := s.identity.RequirePersonID(w, r)
	if !ok {
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	current, exists := s.subscriptions[person]
	if !exists || !s.now().Before(current.ends) {
		httpapi.WriteError(w, 404)
		return
	}
	httpapi.WriteJSON(w, 200, receipt(current))
}

func (s *Study) StartDeliveryStudySubscription(w http.ResponseWriter, r *http.Request) {
	person, ok := s.identity.RequirePersonID(w, r)
	if !ok {
		return
	}
	input, ok := decode[httpapi.DeliveryStudySubscribe](w, r, []string{"planId", "revision", "consent"})
	if !ok {
		return
	}
	if !input.Consent || !studyKey.MatchString(input.PlanId) || input.Revision < 1 {
		httpapi.WriteError(w, 400)
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	now := s.now()
	if current, exists := s.subscriptions[person]; exists && now.Before(current.ends) {
		if current.plan.Id == input.PlanId && current.plan.Revision == input.Revision && !current.cancelled {
			httpapi.WriteJSON(w, 200, receipt(current))
		} else {
			httpapi.WriteError(w, 409)
		}
		return
	}
	p, exists := s.find(input.PlanId)
	if !exists || !p.Published {
		httpapi.WriteError(w, 404)
		return
	}
	if p.Revision != input.Revision {
		httpapi.WriteError(w, 409)
		return
	}
	current, ok := start(p, now, input.Consent, false)
	if !ok {
		httpapi.WriteError(w, 409)
		return
	}
	s.subscriptions[person] = current
	httpapi.WriteJSON(w, 200, receipt(current))
}

func (s *Study) CancelDeliveryStudySubscription(w http.ResponseWriter, r *http.Request) {
	person, ok := s.identity.RequirePersonID(w, r)
	if !ok {
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	current, exists := s.subscriptions[person]
	if !exists {
		httpapi.WriteError(w, 409)
		return
	}
	current, ok = cancel(current, s.now())
	if !ok {
		httpapi.WriteError(w, 409)
		return
	}
	s.subscriptions[person] = current
	httpapi.WriteJSON(w, 200, receipt(current))
}

func (s *Study) EvaluateDeliveryStudyScenario(w http.ResponseWriter, r *http.Request) {
	if _, ok := s.identity.RequireOperator(w, r); !ok {
		return
	}
	input, ok := decode[httpapi.DeliveryStudyScenario](w, r, []string{"planId", "revision", "used", "actions"})
	if !ok {
		return
	}
	s.mu.Lock()
	p, exists := s.find(input.PlanId)
	s.mu.Unlock()
	if !exists {
		httpapi.WriteError(w, 404)
		return
	}
	if p.Revision != input.Revision {
		httpapi.WriteError(w, 409)
		return
	}
	out, status := evaluate(p, input)
	if status != 200 {
		httpapi.WriteError(w, status)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
