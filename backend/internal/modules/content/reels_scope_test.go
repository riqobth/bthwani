package content

import (
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestListPublishedReelsRejectsInvalidTargetScopesBeforeDatabaseAccess(t *testing.T) {
	service := Content{}
	for _, targets := range [][]httpapi.DiscoveryReelTargetType{
		{},
		{"unknown"},
		{httpapi.DiscoveryReelTargetTypeStore, httpapi.DiscoveryReelTargetTypeStore},
	} {
		request := httptest.NewRequest("GET", "/content/reels", nil)
		response := httptest.NewRecorder()
		service.ListPublishedReels(response, request, httpapi.ListPublishedReelsParams{TargetTypes: targets})
		if response.Code != 400 {
			t.Errorf("target scope %v returned HTTP %d, want 400", targets, response.Code)
		}
	}
	zero := 0
	request := httptest.NewRequest("GET", "/content/reels?targetTypes=store&limit=0", nil)
	response := httptest.NewRecorder()
	service.ListPublishedReels(response, request, httpapi.ListPublishedReelsParams{
		TargetTypes: []httpapi.DiscoveryReelTargetType{httpapi.DiscoveryReelTargetTypeStore},
		Limit:       &zero,
	})
	if response.Code != 400 {
		t.Errorf("zero Reel limit returned HTTP %d, want 400", response.Code)
	}
}
