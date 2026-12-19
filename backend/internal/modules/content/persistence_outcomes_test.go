package content

import (
	"net/http"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/modules/content/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/transporttest"
)

func TestContentPersistenceOutcomes(t *testing.T) {
	for _, tc := range []struct {
		operation   string
		query       string
		body        string
		missing     int
		ownerErrors map[string]int
		call        func(Content, http.ResponseWriter, *http.Request)
	}{
		{"ListPublishedBanners", "ListPublishedBanners", ``, 0, nil, func(a Content, w http.ResponseWriter, r *http.Request) { a.ListPublishedBanners(w, r) }},
		{"ListOperatorBanners", "OperatorListBanners", ``, 0, nil, func(a Content, w http.ResponseWriter, r *http.Request) { a.ListOperatorBanners(w, r) }},
		{"CreateOperatorBanner", "OperatorCreateBanner", `{"title":"لافتة","subtitle":"وصف","ctaLabel":"تصفح","targetRoute":"browse","tone":"accent","status":"published","sortOrder":10}`, 0, map[string]int{"22023": 400}, func(a Content, w http.ResponseWriter, r *http.Request) { a.CreateOperatorBanner(w, r) }},
		{"UpdateOperatorBanner", "OperatorUpdateBanner", `{"revision":1,"title":"لافتة","subtitle":"وصف","ctaLabel":"تصفح","targetRoute":"store:3","tone":"highlight","status":"archived","sortOrder":20}`, 404, map[string]int{"22023": 400, "40001": 409}, func(a Content, w http.ResponseWriter, r *http.Request) { a.UpdateOperatorBanner(w, r, 7) }},
	} {
		t.Run(tc.operation, func(t *testing.T) {
			transporttest.CheckJSONQueryOutcome(t, tc.query, tc.body, tc.missing, tc.ownerErrors, func(db transporttest.JSONQuery) http.HandlerFunc {
				a := Content{queries: queries.New(db), requireOperator: transporttest.LinkedSubject}
				return func(w http.ResponseWriter, r *http.Request) { tc.call(a, w, r) }
			})
		})
	}
}
