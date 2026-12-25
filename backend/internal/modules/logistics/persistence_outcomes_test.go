package logistics

import (
	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/modules/logistics/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/transporttest"
	"net/http"
	"testing"
)

func TestLogisticsPersistenceOutcomes(t *testing.T) {
	for _, tc := range []struct {
		operation   string
		query       string
		body        string
		missing     int
		ownerErrors map[string]int
		call        func(Logistics, http.ResponseWriter, *http.Request)
	}{
		{"ListCustomerParcels", "ListCustomerParcels", ``, 403, nil, func(a Logistics, w http.ResponseWriter, r *http.Request) { a.ListCustomerParcels(w, r) }},
		{"GetParcelSubmission", "GetParcelSubmission", ``, 404, nil, func(a Logistics, w http.ResponseWriter, r *http.Request) {
			a.GetParcelSubmission(w, r, uuid.MustParse("88881000-0000-4000-8000-000000000002"))
		}},
		{"ListOperatorParcels", "OperatorListParcels", ``, 0, nil, func(a Logistics, w http.ResponseWriter, r *http.Request) { a.ListOperatorParcels(w, r) }},
		{"CreateParcelRequest", "CreateParcelRequest", `{"pickupAreaId":1,"pickupAddress":"أ","dropoffAreaId":2,"dropoffAddress":"ب","recipientName":"أحمد","parcelDescription":"وثائق","requestId":"88881000-0000-4000-8000-000000000002","pickupLatitude":15.35,"pickupLongitude":44.20,"dropoffLatitude":15.36,"dropoffLongitude":44.21}`, 403, map[string]int{"22023": 400, "23505": 409}, func(a Logistics, w http.ResponseWriter, r *http.Request) { a.CreateParcelRequest(w, r) }},
		{"CancelCustomerParcel", "CancelCustomerParcel", `{"revision":2}`, 404, map[string]int{"22023": 400, "40001": 409}, func(a Logistics, w http.ResponseWriter, r *http.Request) { a.CancelCustomerParcel(w, r, 7) }},
		{"UpdateOperatorParcel", "OperatorUpdateParcel", `{"revision":2,"status":"quoted","quoteMinor":1900,"quoteCurrency":"YER","operatorNote":""}`, 404, map[string]int{"22023": 400, "40001": 409}, func(a Logistics, w http.ResponseWriter, r *http.Request) { a.UpdateOperatorParcel(w, r, 7) }},
		{"ListCaptainParcels", "CaptainListParcels", ``, 403, nil, func(a Logistics, w http.ResponseWriter, r *http.Request) { a.ListCaptainParcels(w, r) }},
		{"TransitionCaptainParcel", "CaptainTransitionParcel", `{"revision":1,"action":"accept"}`, 404, map[string]int{"42501": 403, "22023": 400, "40001": 409}, func(a Logistics, w http.ResponseWriter, r *http.Request) { a.TransitionCaptainParcel(w, r, 7) }},
	} {
		t.Run(tc.operation, func(t *testing.T) {
			transporttest.CheckJSONQueryOutcome(t, tc.query, tc.body, tc.missing, tc.ownerErrors, func(db transporttest.JSONQuery) http.HandlerFunc {
				a := Logistics{queries: queries.New(db), requireLinkedSubject: transporttest.LinkedSubject, requireOperator: transporttest.LinkedSubject}
				return func(w http.ResponseWriter, r *http.Request) { tc.call(a, w, r) }
			})
		})
	}
}
