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

func New(db *pgxpool.Pool, requireCustomer, requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Shopping {
	store := NewStore(db)
	handler := NewHandler(store, requireCustomer).WithWriter(store).WithOperator(requireOperator)
	handler.sites = store
	return &Shopping{handler: handler}
}

func (s *Shopping) ListOperatorShoppingRequests(w http.ResponseWriter, r *http.Request, _ httpapi.ListOperatorShoppingRequestsParams) {
	s.handler.listRequests(w, r, true)
}

func (s *Shopping) IssueOperatorShoppingQuote(w http.ResponseWriter, r *http.Request, id int64) {
	s.handler.HandleQuote(w, r, id, true)
}

func (s *Shopping) AcceptCustomerShoppingQuote(w http.ResponseWriter, r *http.Request, id int64) {
	s.handler.HandleQuote(w, r, id, false)
}

func (s *Shopping) PayCustomerShoppingBalance(w http.ResponseWriter, r *http.Request, id int64) {
	s.handler.HandlePayBalance(w, r, id)
}

func (s *Shopping) AttachCustomerShoppingDestination(w http.ResponseWriter, r *http.Request, id int64) {
	s.handler.HandleAttachDestination(w, r, id)
}

func (s *Shopping) GetCustomerShoppingRequestByKey(w http.ResponseWriter, r *http.Request, key uuid.UUID) {
	s.handler.HandleCustomerRequestByKey(w, r, key)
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

func (s *Shopping) GetOperatorShoppingPurchase(w http.ResponseWriter, r *http.Request, id int64) {
	s.handler.HandleOperatorPurchase(w, r, id)
}

func (s *Shopping) BeginOperatorShoppingPurchase(w http.ResponseWriter, r *http.Request, id int64) {
	s.handler.HandleBeginPurchase(w, r, id)
}

func (s *Shopping) RecordOperatorShoppingPurchaseOutcome(w http.ResponseWriter, r *http.Request, id int64) {
	s.handler.HandlePurchaseOutcome(w, r, id)
}

func (s *Shopping) ListOperatorShoppingHubRequests(w http.ResponseWriter, r *http.Request, _ httpapi.ListOperatorShoppingHubRequestsParams) {
	s.handler.HandleHubRequests(w, r)
}

func (s *Shopping) RecordOperatorShoppingHubReceipt(w http.ResponseWriter, r *http.Request, id int64) {
	s.handler.HandleHubReceipt(w, r, id)
}
