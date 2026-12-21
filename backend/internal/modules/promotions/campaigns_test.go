package promotions

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestCampaignAuthorizationAndValidation(t *testing.T) {
	deny := func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
		httpapi.WriteError(w, 403)
		return uuid.Nil, false
	}
	a := Promotions{requireLinkedSubject: deny, requireOperator: deny}
	for name, call := range map[string]func(http.ResponseWriter, *http.Request){
		"store list":   func(w http.ResponseWriter, r *http.Request) { a.ListStoreMarketingCampaigns(w, r, 1) },
		"create":       func(w http.ResponseWriter, r *http.Request) { a.CreateStoreMarketingCampaign(w, r, 1) },
		"store update": func(w http.ResponseWriter, r *http.Request) { a.SetStoreMarketingCampaignState(w, r, 1, 2) },
		"store results": func(w http.ResponseWriter, r *http.Request) {
			a.GetStoreMarketingResults(w, r, 1, httpapi.GetStoreMarketingResultsParams{Days: 7})
		},
		"operator list": a.ListOperatorMarketingCampaigns,
		"feature":       func(w http.ResponseWriter, r *http.Request) { a.FeatureOperatorMarketingCampaign(w, r, 2) },
		"operator results": func(w http.ResponseWriter, r *http.Request) {
			a.GetOperatorMarketingResults(w, r, httpapi.GetOperatorMarketingResultsParams{Days: 7})
		},
	} {
		t.Run(name, func(t *testing.T) {
			w := httptest.NewRecorder()
			call(w, httptest.NewRequest("GET", "/", nil))
			if w.Code != 403 {
				t.Fatalf("got %d", w.Code)
			}
		})
	}
}
