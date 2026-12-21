package content

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestContentAuthAndValidation(t *testing.T) {
	deny := func(status int) func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, status)
			return uuid.Nil, false
		}
	}
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("14400000-0000-4000-8000-000000000001"), true
	}

	t.Run("operator list requires operator", func(t *testing.T) {
		c := Content{requireOperator: deny(403)}
		rec := httptest.NewRecorder()
		c.ListOperatorBanners(rec, httptest.NewRequest(http.MethodGet, "/operator/content/banners", nil))
		if rec.Code != 403 {
			t.Fatalf("expected 403, got %d", rec.Code)
		}
	})

	t.Run("create rejects invalid target route, tone, status, or empty title before storage", func(t *testing.T) {
		c := Content{requireOperator: allow}
		cases := []struct {
			name string
			body string
		}{
			{"empty title", `{"title":"  ","subtitle":"","ctaLabel":"","targetRoute":"none","tone":"accent","status":"draft","sortOrder":10}`},
			{"external url", `{"title":"Hi","subtitle":"","ctaLabel":"","targetRoute":"https://evil.example","tone":"accent","status":"draft","sortOrder":10}`},
			{"invalid store route", `{"title":"Hi","subtitle":"","ctaLabel":"","targetRoute":"store:0","tone":"accent","status":"draft","sortOrder":10}`},
			{"invalid tone", `{"title":"Hi","subtitle":"","ctaLabel":"","targetRoute":"none","tone":"neon","status":"draft","sortOrder":10}`},
			{"invalid status", `{"title":"Hi","subtitle":"","ctaLabel":"","targetRoute":"none","tone":"accent","status":"deleted","sortOrder":10}`},
			{"negative sort", `{"title":"Hi","subtitle":"","ctaLabel":"","targetRoute":"none","tone":"accent","status":"draft","sortOrder":-1}`},
		}
		for _, tc := range cases {
			t.Run(tc.name, func(t *testing.T) {
				rec := httptest.NewRecorder()
				c.CreateOperatorBanner(rec, httptest.NewRequest(http.MethodPost, "/operator/content/banners", bytes.NewBufferString(tc.body)))
				if rec.Code != 400 {
					t.Fatalf("expected 400, got %d", rec.Code)
				}
			})
		}
	})

	t.Run("update rejects invalid id or zero revision before storage", func(t *testing.T) {
		c := Content{requireOperator: allow}
		rec := httptest.NewRecorder()
		c.UpdateOperatorBanner(rec, httptest.NewRequest(http.MethodPatch, "/operator/content/banners/0", bytes.NewBufferString(`{"revision":1,"title":"A","subtitle":"","ctaLabel":"","targetRoute":"browse","tone":"accent","status":"published","sortOrder":10}`)), 0)
		if rec.Code != 400 {
			t.Fatalf("expected 400 for invalid id, got %d", rec.Code)
		}
		rec2 := httptest.NewRecorder()
		c.UpdateOperatorBanner(rec2, httptest.NewRequest(http.MethodPatch, "/operator/content/banners/1", bytes.NewBufferString(`{"revision":0,"title":"A","subtitle":"","ctaLabel":"","targetRoute":"browse","tone":"accent","status":"published","sortOrder":10}`)), 1)
		if rec2.Code != 400 {
			t.Fatalf("expected 400 for zero revision, got %d", rec2.Code)
		}
	})
}
