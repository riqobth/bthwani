// Package delivery owns the local, non-financial delivery feasibility study.
package delivery

import (
	"regexp"
	"slices"
	"time"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var studyKey = regexp.MustCompile(`^[a-z][a-z0-9-]{0,31}$`)

type subscription struct {
	plan           httpapi.DeliveryStudyPlan
	started        time.Time
	ends           time.Time
	cancelled      bool
	renewalConsent bool
	orders         []string
}

func copyPlan(p httpapi.DeliveryStudyPlan) httpapi.DeliveryStudyPlan {
	p.StoreIds = slices.Clone(p.StoreIds)
	return p
}

func start(p httpapi.DeliveryStudyPlan, at time.Time, consent, renewal bool) (subscription, bool) {
	if !consent || p.Days < 1 {
		return subscription{}, false
	}
	return subscription{plan: copyPlan(p), started: at, ends: at.AddDate(0, 0, p.Days),
		renewalConsent: renewal, orders: []string{}}, true
}

func use(s subscription, at time.Time, order, store string, subtotal int, eligible bool) (subscription, bool) {
	if !studyKey.MatchString(order) || !eligible || !slices.Contains(s.plan.StoreIds, store) ||
		subtotal < s.plan.Minimum || subtotal > 1000000 || at.Before(s.started) {
		return s, false
	}
	if slices.Contains(s.orders, order) {
		return s, true
	}
	if !at.Before(s.ends) || len(s.orders) >= s.plan.Deliveries {
		return s, false
	}
	s.orders = append(slices.Clone(s.orders), order)
	return s, true
}

func cancel(s subscription, at time.Time) (subscription, bool) {
	if at.Before(s.started) || !at.Before(s.ends) {
		return s, false
	}
	s.cancelled = true
	return s, true
}

func renew(s subscription, at time.Time, consent bool) (subscription, bool) {
	if s.cancelled || !s.renewalConsent || !consent || at.Before(s.ends) {
		return s, false
	}
	return start(s.plan, at, true, true)
}

func estimate(p httpapi.DeliveryStudyPlan, used int) httpapi.DeliveryStudyEstimate {
	covered := min(used, p.Deliveries)
	var breakEven *int
	if p.Price == 0 {
		n := 0
		breakEven = &n
	} else if p.Fee > 0 {
		n := (p.Price + p.Fee - 1) / p.Fee
		if n <= p.Deliveries {
			breakEven = &n
		}
	}
	return httpapi.DeliveryStudyEstimate{Covered: covered, Savings: covered*p.Fee - p.Price,
		Margin: p.Price - covered*p.Cost, MaximumCost: p.Deliveries * p.Cost, BreakEven: breakEven,
		SavingsAtZero: -p.Price, SavingsAtCapacity: p.Deliveries*p.Fee - p.Price}
}

func offer(p httpapi.DeliveryStudyPlan) httpapi.DeliveryStudyOffer {
	return httpapi.DeliveryStudyOffer{Id: p.Id, Name: p.Name, Price: p.Price, Deliveries: p.Deliveries,
		Days: p.Days, Minimum: p.Minimum, StoreIds: slices.Clone(p.StoreIds), Published: p.Published, Revision: p.Revision}
}

func receipt(s subscription) httpapi.DeliveryStudySubscription {
	return httpapi.DeliveryStudySubscription{Plan: offer(s.plan), Started: s.started, Ends: s.ends, Cancelled: s.cancelled}
}

var scenarioEpoch = time.Unix(0, 0).UTC()

func scenarioTime(day int) time.Time { return scenarioEpoch.AddDate(0, 0, day) }
func scenarioDay(t time.Time) int    { return int(t.Sub(scenarioEpoch) / (24 * time.Hour)) }

func evaluate(p httpapi.DeliveryStudyPlan, input httpapi.DeliveryStudyScenario) (httpapi.DeliveryStudyScenarioResult, int) {
	out := httpapi.DeliveryStudyScenarioResult{Estimate: estimate(p, input.Used)}
	if input.Used < 0 || input.Used > 1000 || len(input.Actions) > 1002 {
		return out, 400
	}
	var current subscription
	started, previousDay := false, -1
	for _, a := range input.Actions {
		if a.Day < previousDay || a.Day < 0 || a.Day > 36500 || !a.Kind.Valid() {
			return out, 400
		}
		previousDay = a.Day
		at := scenarioTime(a.Day)
		var ok bool
		switch a.Kind {
		case httpapi.DeliveryStudyActionKindStart:
			if started || a.Consent == nil || a.OrderId != nil || a.StoreId != nil || a.Subtotal != nil || a.Eligible != nil {
				return out, 400
			}
			current, ok = start(p, at, *a.Consent, a.RenewalConsent != nil && *a.RenewalConsent)
			started = ok
		case httpapi.DeliveryStudyActionKindUse:
			if !started || a.OrderId == nil || a.StoreId == nil || a.Subtotal == nil || a.Eligible == nil ||
				a.Consent != nil || a.RenewalConsent != nil {
				return out, 400
			}
			current, ok = use(current, at, *a.OrderId, *a.StoreId, *a.Subtotal, *a.Eligible)
		case httpapi.DeliveryStudyActionKindCancel:
			if !started || a.Consent != nil || a.RenewalConsent != nil || a.OrderId != nil || a.StoreId != nil || a.Subtotal != nil || a.Eligible != nil {
				return out, 400
			}
			current, ok = cancel(current, at)
		case httpapi.DeliveryStudyActionKindRenew:
			if !started || a.Consent == nil || a.RenewalConsent != nil || a.OrderId != nil || a.StoreId != nil || a.Subtotal != nil || a.Eligible != nil {
				return out, 400
			}
			current, ok = renew(current, at, *a.Consent)
		}
		if !ok {
			return out, 409
		}
	}
	if started {
		out.Subscription = &httpapi.DeliveryStudyScenarioSubscription{
			StartsDay: scenarioDay(current.started), EndsDay: scenarioDay(current.ends), Cancelled: current.cancelled,
			RenewalConsent: current.renewalConsent, Orders: slices.Clone(current.orders),
		}
	}
	return out, 200
}
