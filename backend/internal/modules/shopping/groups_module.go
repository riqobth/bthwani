package shopping

import (
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"net/http"
)

func (s *Shopping) ListOperatorShoppingGroupCandidates(w http.ResponseWriter, r *http.Request, _ httpapi.ListOperatorShoppingGroupCandidatesParams) {
	s.handler.listGroups(w, r, "candidates")
}
func (s *Shopping) ListOperatorShoppingGroups(w http.ResponseWriter, r *http.Request, _ httpapi.ListOperatorShoppingGroupsParams) {
	s.handler.listGroups(w, r, "operator")
}
func (s *Shopping) ListCaptainShoppingGroups(w http.ResponseWriter, r *http.Request, _ httpapi.ListCaptainShoppingGroupsParams) {
	s.handler.listGroups(w, r, "captain")
}
func (s *Shopping) CreateOperatorShoppingGroup(w http.ResponseWriter, r *http.Request) {
	s.handler.createGroup(w, r)
}
func (s *Shopping) CancelOperatorShoppingGroup(w http.ResponseWriter, r *http.Request, id int64) {
	s.handler.respondGroup(w, r, id, "cancel")
}
func (s *Shopping) AcceptCaptainShoppingGroup(w http.ResponseWriter, r *http.Request, id int64) {
	s.handler.respondGroup(w, r, id, "accept")
}
func (s *Shopping) DeclineCaptainShoppingGroup(w http.ResponseWriter, r *http.Request, id int64) {
	s.handler.respondGroup(w, r, id, "decline")
}
func (s *Shopping) CancelOperatorShoppingGroupItem(w http.ResponseWriter, r *http.Request, id, request int64) {
	s.handler.groupItemAction(w, r, id, request, "cancel_item")
}
func (s *Shopping) ReleaseOperatorShoppingGroupItem(w http.ResponseWriter, r *http.Request, id, request int64) {
	s.handler.groupItemAction(w, r, id, request, "release")
}
func (s *Shopping) ReceiveOperatorShoppingGroupReturn(w http.ResponseWriter, r *http.Request, id, request int64) {
	s.handler.groupItemAction(w, r, id, request, "receive_return")
}
func (s *Shopping) AcknowledgeCaptainShoppingGroupItem(w http.ResponseWriter, r *http.Request, id, request int64) {
	s.handler.groupItemAction(w, r, id, request, "acknowledge")
}
func (s *Shopping) ReturnCaptainShoppingGroupItem(w http.ResponseWriter, r *http.Request, id, request int64) {
	s.handler.groupItemAction(w, r, id, request, "return")
}
func (s *Shopping) GetCaptainShoppingGroupItem(w http.ResponseWriter, r *http.Request, id, request int64) {
	s.handler.groupDetails(w, r, id, request)
}
func (s *Shopping) ConfirmCustomerShoppingGroupDelivery(w http.ResponseWriter, r *http.Request, id, request int64) {
	s.handler.confirmGroup(w, r, id, request)
}
func (s *Shopping) ListCustomerShoppingDeliveryItems(w http.ResponseWriter, r *http.Request, _ httpapi.ListCustomerShoppingDeliveryItemsParams) {
	subject, ok := s.handler.groupSubject(w, r, false)
	if !ok {
		return
	}
	before, ok := groupCursor(w, r)
	if !ok {
		return
	}
	result, err := s.handler.groups.CustomerGroupDeliveries(r.Context(), subject, before)
	writeGroupResult(w, result, err)
}
func (s *Shopping) ListOperatorShoppingLegacyGroups(w http.ResponseWriter, r *http.Request) {
	s.handler.legacyGroups(w, r)
}
func (s *Shopping) ResolveOperatorShoppingLegacyGroup(w http.ResponseWriter, r *http.Request, id int64) {
	s.handler.resolveLegacy(w, r, id)
}

func (s *Shopping) ListOperatorShoppingGroupReadyRequests(w http.ResponseWriter, r *http.Request, _ httpapi.ListOperatorShoppingGroupReadyRequestsParams) {
	s.handler.listGroups(w, r, "ready")
}

func (s *Shopping) ListOperatorShoppingGroupHubItems(w http.ResponseWriter, r *http.Request, _ httpapi.ListOperatorShoppingGroupHubItemsParams) {
	subject, ok := s.handler.groupSubject(w, r, true)
	if !ok {
		return
	}
	before, ok := groupCursor(w, r)
	if !ok {
		return
	}
	result, err := s.handler.groups.ListGroupHubItems(r.Context(), subject, before)
	writeGroupResult(w, result, err)
}

func (s *Shopping) ConfirmCustomerLegacyShoppingDelivery(w http.ResponseWriter, r *http.Request, id int64) {
	s.handler.confirmLegacy(w, r, id)
}
