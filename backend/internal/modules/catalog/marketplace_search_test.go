package catalog

import (
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestPaginateRankedOffersArabicAndBounds(t *testing.T) {
	items := []httpapi.PublicCatalogItem{
		{Id: 1, StoreId: 10, Title: "أرز بسمتي هندي", Unit: "كيلو"},
		{Id: 2, StoreId: 11, Title: "ارز ابيض مصري", Unit: "كيلو"},
		{Id: 3, StoreId: 10, Title: "حليب طازج", Unit: "لتر"},
	}

	got := paginateRankedOffers(items, "ارز", 0)
	if len(got) != 2 {
		t.Fatalf("expected 2 Arabic-normalized rice matches, got %d", len(got))
	}
	if got[0].StoreId == 0 || got[1].StoreId == 0 {
		t.Fatalf("expected store IDs preserved on cross-store results")
	}

	empty := paginateRankedOffers(items, "ارز", 10)
	if len(empty) != 0 {
		t.Fatalf("expected empty page past end offset, got %d", len(empty))
	}

	exact := paginateRankedOffers(items, "2", 0)
	if len(exact) != 1 || exact[0].Id != 2 {
		t.Fatalf("expected exact ID match for offer 2, got %+v", exact)
	}
}
