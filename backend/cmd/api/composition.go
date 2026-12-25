package main

import (
	"net/http"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/appearance"
	"github.com/riqobth/bthwani/backend/internal/modules/catalog"
	"github.com/riqobth/bthwani/backend/internal/modules/commerce"
	"github.com/riqobth/bthwani/backend/internal/modules/content"
	"github.com/riqobth/bthwani/backend/internal/modules/developer"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery"
	"github.com/riqobth/bthwani/backend/internal/modules/finance"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment"
	"github.com/riqobth/bthwani/backend/internal/modules/geography"
	"github.com/riqobth/bthwani/backend/internal/modules/identity"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory"
	"github.com/riqobth/bthwani/backend/internal/modules/logistics"
	"github.com/riqobth/bthwani/backend/internal/modules/logistics/parcelpolicy"
	"github.com/riqobth/bthwani/backend/internal/modules/logistics/services"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants"
	"github.com/riqobth/bthwani/backend/internal/modules/mobility"
	"github.com/riqobth/bthwani/backend/internal/modules/notifications"
	"github.com/riqobth/bthwani/backend/internal/modules/promotions"
	"github.com/riqobth/bthwani/backend/internal/modules/shopping"
	"github.com/riqobth/bthwani/backend/internal/modules/support"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// api composes admitted domain adapters; no storage bindings or business implementation.
type api struct {
	*appearance.Appearance
	*identity.Identity
	*notifications.Notifications
	*merchants.Merchants
	*catalog.Catalog
	*inventory.Inventory
	*commerce.Commerce
	*content.Content
	*developer.Developer
	*finance.Finance
	*fulfillment.Fulfillment
	*geography.Geography
	*logistics.Logistics
	*parcelpolicy.Policy
	*services.Services
	*mobility.Mobility
	*promotions.Promotions
	*shopping.Shopping
	*support.Support
	*discovery.Discovery
}

var _ httpapi.ServerInterface = api{}

func newAPI(db *pgxpool.Pool, identityURL string, client *http.Client) api {
	i := identity.New(db, identityURL, client)
	m := merchants.New(db, i.RequireSubject, i.RequireOperator, i.RequirePersonID, i.RequireLinkedPersonID)
	return api{Appearance: appearance.New(db, i.RequireSubject, i.RequireOperator), Identity: i, Notifications: notifications.New(db, i.RequireLinkedSubject), Merchants: m, Support: support.New(db, i.RequireLinkedSubject, i.RequireOperator), Discovery: discovery.New(db, i.RequireLinkedSubject, i.RequireOperator),
		Catalog:     catalog.New(db, i.RequireLinkedSubject, m.OwnsStore, m.IsPublishedStore),
		Inventory:   inventory.New(db, i.RequireLinkedSubject),
		Commerce:    commerce.New(db, i.RequireLinkedSubject, i.RequireOperator, m.OwnsStore),
		Content:     content.New(db, i.RequireOperator),
		Developer:   developer.New(db, i.RequireOperator),
		Finance:     finance.New(db, i.RequireLinkedSubject, i.RequireOperator),
		Fulfillment: fulfillment.New(db, i.RequireSubject, i.RequireLinkedSubject, i.RequireOperator, m.OwnsStore),
		Geography:   geography.New(db, i.RequireOperator, i.RequireLinkedSubject),
		Logistics:   logistics.New(db, i.RequireLinkedSubject, i.RequireOperator),
		Policy:      parcelpolicy.New(db, i.RequireLinkedSubject, i.RequireOperator),
		Services:    services.New(db, i.RequireLinkedSubject, i.RequireOperator),
		Mobility:    mobility.New(db, i.RequireLinkedSubject, i.RequireOperator),
		Promotions:  promotions.New(db, i.RequireLinkedSubject, i.RequireOperator),
		Shopping:    shopping.New(db, i.RequireLinkedSubject, i.RequireOperator),
	}
}
