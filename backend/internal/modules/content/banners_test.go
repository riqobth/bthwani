package content

import (
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestValidBannerDestinationMatrix(t *testing.T) {
	storeID, offerID := int64(4), int64(9)
	unsafeID := int64(9007199254740992)
	cases := []struct {
		name      string
		placement httpapi.BannerPlacement
		dest      httpapi.BannerDestination
		valid     bool
	}{
		{"discovery without destination", httpapi.BannerPlacementDiscovery, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindNone}, true},
		{"discovery market destination", httpapi.BannerPlacementDiscovery, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindMarket}, true},
		{"reservation placement rejects market", httpapi.BannerPlacementReservations, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindMarket}, false},
		{"discovery reservations destination", httpapi.BannerPlacementDiscovery, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindReservations}, true},
		{"discovery Store destination", httpapi.BannerPlacementDiscovery, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindStore, StoreId: &storeID}, true},
		{"discovery rejects reservation offer", httpapi.BannerPlacementDiscovery, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindReservationOffer, StoreId: &storeID, OfferId: &offerID}, false},
		{"discovery rejects extra offer ID", httpapi.BannerPlacementDiscovery, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindStore, StoreId: &storeID, OfferId: &offerID}, false},
		{"reservations without destination", httpapi.BannerPlacementReservations, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindNone}, true},
		{"reservation offer requires pair", httpapi.BannerPlacementReservations, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindReservationOffer, StoreId: &storeID, OfferId: &offerID}, true},
		{"reservation offer rejects missing Store", httpapi.BannerPlacementReservations, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindReservationOffer, OfferId: &offerID}, false},
		{"reservation offer rejects missing offer", httpapi.BannerPlacementReservations, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindReservationOffer, StoreId: &storeID}, false},
		{"reservation placement rejects discovery destination", httpapi.BannerPlacementReservations, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindBrowse}, false},
		{"Store destination rejects unsafe ID", httpapi.BannerPlacementDiscovery, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindStore, StoreId: &unsafeID}, false},
		{"offer requires Store", httpapi.BannerPlacementDiscoveryOffers, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindStore, StoreId: &storeID}, true},
		{"offer rejects unrelated destination", httpapi.BannerPlacementDiscoveryOffers, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindBrowse}, false},
		{"offer rejects missing Store", httpapi.BannerPlacementDiscoveryOffers, httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindStore}, false},
		{"unknown placement rejected", httpapi.BannerPlacement("unknown"), httpapi.BannerDestination{Kind: httpapi.BannerDestinationKindNone}, false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := validBannerDestination(tc.placement, tc.dest); got != tc.valid {
				t.Fatalf("validBannerDestination(%q, %#v) = %t, want %t", tc.placement, tc.dest, got, tc.valid)
			}
		})
	}
}
