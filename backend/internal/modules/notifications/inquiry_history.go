package notifications

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/notifications/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a *Notifications) ListInquiryNotifications(w http.ResponseWriter, r *http.Request, p httpapi.ListInquiryNotificationsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if len(r.URL.Query()["storeId"]) > 1 || len(r.URL.Query()["before"]) > 1 ||
		(p.StoreId != nil && !httpapi.ValidSafeID(*p.StoreId)) || (p.Before != nil && !httpapi.ValidSafeID(*p.Before)) {
		httpapi.WriteError(w, 400)
		return
	}
	number := func(n *int64) pgtype.Int8 {
		if n == nil {
			return pgtype.Int8{}
		}
		return pgtype.Int8{Int64: *n, Valid: true}
	}
	raw, err := a.queries.InquiryHistory(r.Context(), queries.InquiryHistoryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: number(p.StoreId), BeforeID: number(p.Before)})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var page httpapi.InquiryNotificationHistory
		if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 20 || (page.More && len(page.Items) != 20) {
			return false
		}
		for i, n := range page.Items {
			if !httpapi.ValidSafeID(n.Id) || !httpapi.ValidSafeID(n.StoreId) || !httpapi.ValidSafeID(n.InquiryId) || n.SentAt.IsZero() ||
				(p.StoreId != nil && n.StoreId != *p.StoreId) || (p.Before != nil && n.Id >= *p.Before) || (i > 0 && page.Items[i-1].Id <= n.Id) {
				return false
			}
		}
		return true
	})
}
