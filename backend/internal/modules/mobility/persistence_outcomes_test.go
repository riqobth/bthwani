package mobility

import (
	"net/http"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/modules/mobility/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/transporttest"
)

func TestMobilityPersistenceOutcomes(t *testing.T) {
	for _, tc := range []struct {
		operation   string
		query       string
		body        string
		missing     int
		ownerErrors map[string]int
		call        func(Mobility, http.ResponseWriter, *http.Request)
	}{
		{"ListCustomerRides", "ListCustomerRides", ``, 403, nil, func(a Mobility, w http.ResponseWriter, r *http.Request) { a.ListCustomerRides(w, r) }},
		{"ListCaptainRides", "CaptainListRides", ``, 403, nil, func(a Mobility, w http.ResponseWriter, r *http.Request) { a.ListCaptainRides(w, r) }},
		{"ListOperatorRides", "OperatorListRides", ``, 0, nil, func(a Mobility, w http.ResponseWriter, r *http.Request) { a.ListOperatorRides(w, r) }},
		{"RequestRide", "RequestRide", `{"pickupAreaId":1,"pickupAddress":"أ","dropoffAreaId":2,"dropoffAddress":"ب","vehicleClass":"economy"}`, 403, map[string]int{"22023": 400}, func(a Mobility, w http.ResponseWriter, r *http.Request) { a.RequestRide(w, r) }},
		{"CancelCustomerRide", "CancelCustomerRide", `{"revision":2}`, 404, map[string]int{"22023": 400, "40001": 409}, func(a Mobility, w http.ResponseWriter, r *http.Request) { a.CancelCustomerRide(w, r, 7) }},
		{"TransitionCaptainRide", "CaptainTransitionRide", `{"revision":2,"action":"accept"}`, 404, map[string]int{"22023": 400, "40001": 409}, func(a Mobility, w http.ResponseWriter, r *http.Request) { a.TransitionCaptainRide(w, r, 7) }},
	} {
		t.Run(tc.operation, func(t *testing.T) {
			transporttest.CheckJSONQueryOutcome(t, tc.query, tc.body, tc.missing, tc.ownerErrors, func(db transporttest.JSONQuery) http.HandlerFunc {
				a := Mobility{queries: queries.New(db), requireLinkedSubject: transporttest.LinkedSubject, requireOperator: transporttest.LinkedSubject}
				return func(w http.ResponseWriter, r *http.Request) { tc.call(a, w, r) }
			})
		})
	}
}
