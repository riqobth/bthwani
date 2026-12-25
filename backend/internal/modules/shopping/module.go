package shopping

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// Shopping adapts assisted global shopping to httpapi.ServerInterface.
type Shopping struct {
	handler *Handler
}

func New(db *pgxpool.Pool, requireCustomer func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Shopping {
	store := NewStore(db)
	return &Shopping{handler: NewHandler(store, requireCustomer).WithWriter(store)}
}

func (s *Shopping) ListCustomerShoppingRequests(w http.ResponseWriter, r *http.Request, _ httpapi.ListCustomerShoppingRequestsParams) {
	s.handler.HandleListCustomerRequests(w, r)
}

func (s *Shopping) CreateShoppingRequest(w http.ResponseWriter, r *http.Request) {
	s.handler.HandleCreateRequest(w, r)
}

func (s *Shopping) CancelShoppingRequest(w http.ResponseWriter, r *http.Request, id int64) {
	s.handler.HandleCancelRequest(w, r, id)
}
