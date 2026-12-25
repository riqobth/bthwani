package developer

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// Developer adapts the developer administration module to httpapi.ServerInterface.
type Developer struct {
	handler *Handler
}

func New(db *pgxpool.Pool, requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Developer {
	store := NewStore(db)
	return &Developer{handler: NewHandler(store, requireOperator).WithWriter(store)}
}

func (d *Developer) ListDeveloperCredentials(w http.ResponseWriter, r *http.Request, _ httpapi.ListDeveloperCredentialsParams) {
	d.handler.HandleListCredentials(w, r)
}

func (d *Developer) CreateDeveloperCredential(w http.ResponseWriter, r *http.Request) {
	d.handler.HandleCreateCredential(w, r)
}

func (d *Developer) RevokeDeveloperCredential(w http.ResponseWriter, r *http.Request, id int64) {
	d.handler.HandleRevokeCredential(w, r, id)
}

func (d *Developer) ListDeveloperDeliveries(w http.ResponseWriter, r *http.Request, _ httpapi.ListDeveloperDeliveriesParams) {
	d.handler.HandleListDeliveries(w, r)
}

func (d *Developer) CreateDeveloperWebhook(w http.ResponseWriter, r *http.Request) {
	d.handler.HandleCreateWebhookEndpoint(w, r)
}
