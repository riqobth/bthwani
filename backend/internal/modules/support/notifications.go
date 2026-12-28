package support

import (
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (s Support) ListCustomerSupportNotifications(w http.ResponseWriter, r *http.Request, p httpapi.ListCustomerSupportNotificationsParams) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	cut, ok := cursor(r, p.Before)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.UnreadNotifications(r.Context(), queries.UnreadNotificationsParams{Subject: subject, BeforeID: cut})
	respond(w, raw, err, func(page httpapi.SupportNotificationPage) bool {
		if page.Items == nil || len(page.Items) > 50 || (page.More && len(page.Items) != 50) {
			return false
		}
		for i, n := range page.Items {
			if !httpapi.ValidSafeID(n.Id) || !httpapi.ValidSafeID(n.CaseId) || !n.Kind.Valid() || n.CreatedAt.IsZero() || (p.Before != nil && n.Id >= *p.Before) || (i > 0 && page.Items[i-1].Id <= n.Id) {
				return false
			}
		}
		return true
	})
}

func (s Support) ReadCustomerSupportNotification(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	status, err := s.queries.ReadNotification(r.Context(), queries.ReadNotificationParams{Subject: subject, Target: id})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if status != 200 {
		if status == 404 {
			httpapi.WriteError(w, 404)
		} else {
			httpapi.WriteError(w, 503)
		}
		return
	}
	httpapi.WriteJSON(w, 200, httpapi.SupportNotificationRead{Id: id})
}

func (s Support) ListCustomerSupportNotificationHistory(w http.ResponseWriter, r *http.Request, p httpapi.ListCustomerSupportNotificationHistoryParams) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	cut, ok := cursor(r, p.Before)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.NotificationHistory(r.Context(), queries.NotificationHistoryParams{Subject: subject, BeforeID: cut})
	respond(w, raw, err, func(page httpapi.SupportNotificationHistoryPage) bool {
		if page.Items == nil || len(page.Items) > 50 || (page.More && len(page.Items) != 50) {
			return false
		}
		for i, n := range page.Items {
			if !httpapi.ValidSafeID(n.Id) || !httpapi.ValidSafeID(n.CaseId) || !n.Kind.Valid() || n.CreatedAt.IsZero() || (p.Before != nil && n.Id >= *p.Before) || (i > 0 && page.Items[i-1].Id <= n.Id) {
				return false
			}
		}
		return true
	})
}
