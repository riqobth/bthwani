package developer

import (
	"context"
	"net/http"
	"strconv"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// Developer adapts the developer administration module to httpapi.ServerInterface
// and exposes webhook management, scoped synthetic consumer routes, and delivery runner wiring.
type Developer struct {
	handler *Handler
	store   *Store
	cipher  *SecretCipher
	runner  *DeliveryRunner
}

func New(db *pgxpool.Pool, requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Developer {
	store := NewStore(db)
	handler := NewHandler(store, requireOperator).WithWriter(store).WithCredentialLookup(store)
	return &Developer{handler: handler, store: store}
}

func (d *Developer) WithOrderReader(orders OrderReader) *Developer {
	d.handler.WithOrderReader(orders)
	return d
}

// ConfigureWebhookSigning enables protected webhook secret storage and durable
// delivery dispatch. When unconfigured, webhook registration fails closed with 503.
func (d *Developer) ConfigureWebhookSigning(cipher *SecretCipher, allowLoopbackHTTP bool) {
	d.cipher = cipher
	d.store.WithAllowLoopbackHTTP(allowLoopbackHTTP)
	d.handler.WithWebhookCipher(cipher, allowLoopbackHTTP)
	if cipher != nil {
		d.runner = NewDeliveryRunner(d.store, cipher, allowLoopbackHTTP)
	} else {
		d.runner = nil
	}
}

// RunDeliveryRunner processes pending durable webhook deliveries until ctx is cancelled.
func (d *Developer) RunDeliveryRunner(ctx context.Context, interval time.Duration) {
	if d == nil || d.runner == nil {
		return
	}
	d.runner.Run(ctx, interval)
}

// RegisterRoutes mounts developer routes not yet declared in openapi.json.
func (d *Developer) RegisterRoutes(mux *http.ServeMux) {
	mux.HandleFunc("POST /operator/developer/webhooks/{id}/revoke", func(w http.ResponseWriter, r *http.Request) {
		id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
		if err != nil || id < 1 {
			http.Error(w, "invalid endpoint id", http.StatusBadRequest)
			return
		}
		d.handler.HandleRevokeWebhookEndpoint(w, r, id)
	})
	mux.HandleFunc("GET /developer/v1/orders", d.handler.HandleConsumerOrders)
}

func (d *Developer) ListDeveloperCredentials(w http.ResponseWriter, r *http.Request, _ httpapi.ListDeveloperCredentialsParams) {
	d.handler.HandleListCredentials(w, r)
}

func (d *Developer) ListDeveloperWebhooks(w http.ResponseWriter, r *http.Request, _ httpapi.ListDeveloperWebhooksParams) {
	d.handler.HandleListWebhookEndpoints(w, r)
}

func (d *Developer) CreateDeveloperCredential(w http.ResponseWriter, r *http.Request) {
	d.handler.HandleCreateCredential(w, r)
}

func (d *Developer) RevokeDeveloperCredential(w http.ResponseWriter, r *http.Request, id int64) {
	d.handler.HandleRevokeCredential(w, r, id)
}

func (d *Developer) RotateDeveloperCredential(w http.ResponseWriter, r *http.Request, id int64) {
	d.handler.HandleRotateCredential(w, r, id)
}

func (d *Developer) ResolveDeveloperManagementRequest(w http.ResponseWriter, r *http.Request, id uuid.UUID) {
	d.handler.HandleResolveManagementRequest(w, r, id)
}

func (d *Developer) ListDeveloperDeliveries(w http.ResponseWriter, r *http.Request, _ httpapi.ListDeveloperDeliveriesParams) {
	d.handler.HandleListDeliveries(w, r)
}

func (d *Developer) CreateDeveloperWebhook(w http.ResponseWriter, r *http.Request) {
	d.handler.HandleCreateWebhookEndpoint(w, r)
}
