package fulfillment

import (
	"net/http"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/transporttest"
)

func TestFulfillmentPersistenceOutcomes(t *testing.T) {
	for _, tc := range []struct {
		operation   string
		query       string
		body        string
		missing     int
		ownerErrors map[string]int
		call        func(Fulfillment, http.ResponseWriter, *http.Request)
	}{
		{"GetCaptainVehicle", "GetCaptainVehicle", ``, 404, nil, func(a Fulfillment, w http.ResponseWriter, r *http.Request) { a.GetCaptainVehicle(w, r) }},
		{"ListOperatorVehicles", "OperatorListVehicles", ``, 0, nil, func(a Fulfillment, w http.ResponseWriter, r *http.Request) { a.ListOperatorVehicles(w, r) }},
		{"UpsertCaptainVehicle", "UpsertCaptainVehicle", `{"vehicleType":"motorcycle","plateNumber":"B-12","makeModel":"Test","color":"red","revision":2}`, 404, map[string]int{"22023": 400, "40001": 409}, func(a Fulfillment, w http.ResponseWriter, r *http.Request) { a.UpsertCaptainVehicle(w, r) }},
		{"ReviewOperatorVehicle", "OperatorReviewVehicle", `{"revision":2,"state":"rejected","note":"راجع المستند"}`, 404, map[string]int{"22023": 400, "40001": 409}, func(a Fulfillment, w http.ResponseWriter, r *http.Request) { a.ReviewOperatorVehicle(w, r, 7) }},
	} {
		t.Run(tc.operation, func(t *testing.T) {
			transporttest.CheckJSONQueryOutcome(t, tc.query, tc.body, tc.missing, tc.ownerErrors, func(db transporttest.JSONQuery) http.HandlerFunc {
				a := Fulfillment{queries: queries.New(db), linkedSubject: transporttest.LinkedSubject, requireOperator: transporttest.LinkedSubject}
				return func(w http.ResponseWriter, r *http.Request) { tc.call(a, w, r) }
			})
		})
	}
}
