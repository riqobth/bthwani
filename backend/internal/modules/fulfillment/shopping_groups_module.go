package fulfillment

import (
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"net/http"
)

func (s *Fulfillment) ListOperatorShoppingGroupCandidates(w http.ResponseWriter, r *http.Request, _ httpapi.ListOperatorShoppingGroupCandidatesParams) {
	s.groups.listGroups(w, r, "candidates")
}
func (s *Fulfillment) ListOperatorShoppingGroups(w http.ResponseWriter, r *http.Request, _ httpapi.ListOperatorShoppingGroupsParams) {
	s.groups.listGroups(w, r, "operator")
}
func (s *Fulfillment) ListCaptainShoppingGroups(w http.ResponseWriter, r *http.Request, _ httpapi.ListCaptainShoppingGroupsParams) {
	s.groups.listGroups(w, r, "captain")
}
func (s *Fulfillment) CreateOperatorShoppingGroup(w http.ResponseWriter, r *http.Request) {
	s.groups.createGroup(w, r)
}
func (s *Fulfillment) CancelOperatorShoppingGroup(w http.ResponseWriter, r *http.Request, id int64) {
	s.groups.respondGroup(w, r, id, "cancel")
}
func (s *Fulfillment) AcceptCaptainShoppingGroup(w http.ResponseWriter, r *http.Request, id int64) {
	s.groups.respondGroup(w, r, id, "accept")
}
func (s *Fulfillment) DeclineCaptainShoppingGroup(w http.ResponseWriter, r *http.Request, id int64) {
	s.groups.respondGroup(w, r, id, "decline")
}
func (s *Fulfillment) CancelOperatorShoppingGroupItem(w http.ResponseWriter, r *http.Request, id, request int64) {
	s.groups.groupItemAction(w, r, id, request, "cancel_item")
}
func (s *Fulfillment) ReleaseOperatorShoppingGroupItem(w http.ResponseWriter, r *http.Request, id, request int64) {
	s.groups.groupItemAction(w, r, id, request, "release")
}
func (s *Fulfillment) ReceiveOperatorShoppingGroupReturn(w http.ResponseWriter, r *http.Request, id, request int64) {
	s.groups.groupItemAction(w, r, id, request, "receive_return")
}
func (s *Fulfillment) AcknowledgeCaptainShoppingGroupItem(w http.ResponseWriter, r *http.Request, id, request int64) {
	s.groups.groupItemAction(w, r, id, request, "acknowledge")
}
func (s *Fulfillment) ReturnCaptainShoppingGroupItem(w http.ResponseWriter, r *http.Request, id, request int64) {
	s.groups.groupItemAction(w, r, id, request, "return")
}
func (s *Fulfillment) GetCaptainShoppingGroupItem(w http.ResponseWriter, r *http.Request, id, request int64) {
	s.groups.groupDetails(w, r, id, request)
}
func (s *Fulfillment) ConfirmCustomerShoppingGroupDelivery(w http.ResponseWriter, r *http.Request, id, request int64) {
	s.groups.confirmGroup(w, r, id, request)
}
func (s *Fulfillment) ListCustomerShoppingDeliveryItems(w http.ResponseWriter, r *http.Request, _ httpapi.ListCustomerShoppingDeliveryItemsParams) {
	subject, ok := s.groups.groupSubject(w, r, false)
	if !ok {
		return
	}
	before, ok := groupCursor(w, r)
	if !ok {
		return
	}
	result, err := s.groups.groups.CustomerGroupDeliveries(r.Context(), subject, before)
	writeGroupResult(w, result, err)
}
func (s *Fulfillment) ListOperatorShoppingLegacyGroups(w http.ResponseWriter, r *http.Request) {
	s.groups.legacyGroups(w, r)
}
func (s *Fulfillment) ResolveOperatorShoppingLegacyGroup(w http.ResponseWriter, r *http.Request, id int64) {
	s.groups.resolveLegacy(w, r, id)
}

func (s *Fulfillment) ListOperatorShoppingGroupReadyRequests(w http.ResponseWriter, r *http.Request, _ httpapi.ListOperatorShoppingGroupReadyRequestsParams) {
	s.groups.listGroups(w, r, "ready")
}

func (s *Fulfillment) ListOperatorShoppingGroupHubItems(w http.ResponseWriter, r *http.Request, _ httpapi.ListOperatorShoppingGroupHubItemsParams) {
	subject, ok := s.groups.groupSubject(w, r, true)
	if !ok {
		return
	}
	before, ok := groupCursor(w, r)
	if !ok {
		return
	}
	result, err := s.groups.groups.ListGroupHubItems(r.Context(), subject, before)
	writeGroupResult(w, result, err)
}

func (s *Fulfillment) ConfirmCustomerLegacyShoppingDelivery(w http.ResponseWriter, r *http.Request, id int64) {
	s.groups.confirmLegacy(w, r, id)
}
