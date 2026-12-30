package promotions

import (
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/promotions/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func deliveryError(w http.ResponseWriter, err error) {
	switch httpapi.PGCode(err) {
	case "BT014", "40001", "23505":
		httpapi.WriteError(w, 409)
	case "22023", "22P02", "22003", "23502", "23514":
		httpapi.WriteError(w, 400)
	case "42501":
		httpapi.WriteError(w, 403)
	default:
		httpapi.WriteError(w, 503)
	}
}

func writeDeliveryJSON(w http.ResponseWriter, raw []byte, err error, missing bool) {
	if err != nil {
		deliveryError(w, err)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		if missing {
			httpapi.WriteError(w, 404)
		} else {
			httpapi.WriteError(w, 503)
		}
		return
	}
	if !json.Valid(raw) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func (a Promotions) ListDeliveryStudyStores(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.ReadSyntheticDeliveryStores(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	writeDeliveryJSON(w, raw, err, false)
}
func (a Promotions) readDeliveryPlans(w http.ResponseWriter, r *http.Request, operator bool) {
	w.Header().Set("Cache-Control", "no-store")
	var subject uuid.UUID
	var ok bool
	if operator {
		subject, ok = a.requireOperator(w, r)
	} else {
		subject, ok = a.requireLinkedSubject(w, r)
	}
	if !ok {
		return
	}
	raw, err := a.queries.ReadSyntheticDeliveryPlans(r.Context(), queries.ReadSyntheticDeliveryPlansParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, OperatorView: operator})
	writeDeliveryJSON(w, raw, err, false)
}
func (a Promotions) ListDeliveryStudyPlans(w http.ResponseWriter, r *http.Request) {
	a.readDeliveryPlans(w, r, false)
}
func (a Promotions) ListOperatorDeliveryStudyPlans(w http.ResponseWriter, r *http.Request) {
	a.readDeliveryPlans(w, r, true)
}
func (a Promotions) GetDeliveryStudySubscription(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.ReadSyntheticDeliverySubscription(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	writeDeliveryJSON(w, raw, err, true)
}

func (a Promotions) writeDelivery(w http.ResponseWriter, r *http.Request, kind, planID string, required []string) {
	w.Header().Set("Cache-Control", "no-store")
	var subject uuid.UUID
	var ok bool
	if kind == "plan" {
		subject, ok = a.requireOperator(w, r)
	} else {
		subject, ok = a.requireLinkedSubject(w, r)
	}
	if !ok {
		return
	}
	if r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 16384, required, nil)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	requestID, ok := httpapi.ParseCanonicalUUID(fields["requestId"])
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	delete(fields, "requestId")
	if kind == "plan" {
		if !studyKey.MatchString(planID) {
			httpapi.WriteError(w, 400)
			return
		}
		fields["planId"] = planID
	}
	payload, err := json.Marshal(fields)
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	// Decode into the contract types before passing values to the domain.
	switch kind {
	case "plan":
		var v httpapi.DeliveryStudyPlanUpdate
		if json.Unmarshal(payload, &v) != nil || v.Revision < 1 || v.Revision >= 2147483647 ||
			v.Price < 0 || v.Price > 1000000 || v.Deliveries < 1 || v.Deliveries > 1000 || v.Days < 1 || v.Days > 365 ||
			v.Minimum < 0 || v.Minimum > 1000000 || v.Fee < 0 || v.Fee > 1000000 || v.Cost < 0 || v.Cost > 1000000 ||
			len(v.StoreIds) < 1 || len(v.StoreIds) > 30 {
			httpapi.WriteError(w, 400)
			return
		}
		for _, id := range v.StoreIds {
			n, err := strconv.ParseInt(id, 10, 64)
			if err != nil || !httpapi.ValidSafeID(n) || strconv.FormatInt(n, 10) != id {
				httpapi.WriteError(w, 400)
				return
			}
		}
	case "subscribe":
		var v httpapi.DeliveryStudySubscribe
		if json.Unmarshal(payload, &v) != nil || !v.Consent || !studyKey.MatchString(v.PlanId) || v.Revision < 1 || v.Revision > 2147483647 {
			httpapi.WriteError(w, 400)
			return
		}
	case "cancel":
		if _, valid := httpapi.ParseCanonicalUUID(fields["subscriptionId"]); !valid {
			httpapi.WriteError(w, 400)
			return
		}
	}
	raw, err := a.queries.WriteSyntheticDelivery(r.Context(), queries.WriteSyntheticDeliveryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestID: pgtype.UUID{Bytes: requestID, Valid: true}, Kind: kind, Payload: payload})
	writeDeliveryJSON(w, raw, err, false)
}
func (a Promotions) UpdateDeliveryStudyPlan(w http.ResponseWriter, r *http.Request, id string) {
	a.writeDelivery(w, r, "plan", id, []string{"requestId", "revision", "price", "deliveries", "days", "minimum", "fee", "cost", "storeIds", "published"})
}
func (a Promotions) StartDeliveryStudySubscription(w http.ResponseWriter, r *http.Request) {
	a.writeDelivery(w, r, "subscribe", "", []string{"requestId", "planId", "revision", "consent"})
}
func (a Promotions) CancelDeliveryStudySubscription(w http.ResponseWriter, r *http.Request) {
	a.writeDelivery(w, r, "cancel", "", []string{"requestId", "subscriptionId"})
}
func (a Promotions) EvaluateDeliveryStudyScenario(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 256<<10, []string{"planId", "revision", "used", "actions"}, nil)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	actions, valid := fields["actions"].([]any)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	for _, action := range actions {
		item, ok := action.(map[string]any)
		if !ok || item["kind"] == nil || item["day"] == nil {
			httpapi.WriteError(w, 400)
			return
		}
		for _, value := range item {
			if value == nil {
				httpapi.WriteError(w, 400)
				return
			}
		}
	}
	raw, err := json.Marshal(fields)
	var input httpapi.DeliveryStudyScenario
	if err != nil || json.Unmarshal(raw, &input) != nil || !studyKey.MatchString(input.PlanId) {
		httpapi.WriteError(w, 400)
		return
	}
	plans, err := a.queries.ReadSyntheticDeliveryPlans(r.Context(), queries.ReadSyntheticDeliveryPlansParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, OperatorView: true})
	if err != nil {
		deliveryError(w, err)
		return
	}
	var list []httpapi.DeliveryStudyPlan
	if json.Unmarshal(plans, &list) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	for _, p := range list {
		if p.Id != input.PlanId {
			continue
		}
		if p.Revision != input.Revision {
			httpapi.WriteError(w, 409)
			return
		}
		result, status := evaluate(p, input)
		if status != 200 {
			httpapi.WriteError(w, status)
			return
		}
		httpapi.WriteJSON(w, 200, result)
		return
	}
	httpapi.WriteError(w, 404)
}
