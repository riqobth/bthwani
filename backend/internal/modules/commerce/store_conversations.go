package commerce

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Commerce) ListStoreConversations(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListStoreConversationsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()["before"]) > 1 || (p.Before != nil && !httpapi.ValidSafeID(*p.Before)) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreConversations(r.Context(), queries.StoreConversationsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, BeforeID: inquiryNumber(p.Before)})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "400":
		httpapi.WriteError(w, 400)
		return
	}
	var page httpapi.StoreConversationInbox
	if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 50 || page.More && len(page.Items) != 50 {
		httpapi.WriteError(w, 503)
		return
	}
	for i, item := range page.Items {
		if !item.Kind.Valid() || !httpapi.ValidSafeID(item.Id) || !httpapi.ValidSafeID(item.LatestId) ||
			!validMessageBody(item.Body) || item.SentAt.IsZero() || (i > 0 && page.Items[i-1].LatestId <= item.LatestId) ||
			(p.Before != nil && item.LatestId >= *p.Before) {
			httpapi.WriteError(w, 503)
			return
		}
	}
	w.Header().Set("Cache-Control", "private, no-store")
	httpapi.WriteJSON(w, 200, page)
}
