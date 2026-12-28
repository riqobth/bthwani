package notifications

import (
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/notifications/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validReorderAlert(a httpapi.ReorderAlert, store int64) bool {
	return a.StoreId == store && httpapi.ValidSafeID(a.Id) && httpapi.ValidSafeID(a.ItemId) &&
		a.StockId != uuid.Nil && a.Title != "" && httpapi.ValidTextField(a.Title, 120) &&
		a.LocationName != "" && httpapi.ValidTextField(a.LocationName, 120) &&
		a.Unit != "" && httpapi.ValidTextField(a.Unit, 40) && a.AvailableQty >= 0 &&
		a.Threshold > a.AvailableQty && !a.TriggeredAt.IsZero()
}

func (a *Notifications) ListStoreReorderAlerts(w http.ResponseWriter, r *http.Request, store int64, params httpapi.ListStoreReorderAlertsParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var before pgtype.Int8
	if !httpapi.ValidSafeID(store) || len(r.URL.Query()["before"]) > 1 {
		httpapi.WriteError(w, 400)
		return
	}
	if params.Before != nil {
		n, err := strconv.ParseInt(*params.Before, 10, 64)
		if err != nil || !httpapi.ValidSafeID(n) || strconv.FormatInt(n, 10) != *params.Before {
			httpapi.WriteError(w, 400)
			return
		}
		before = pgtype.Int8{Int64: n, Valid: true}
	}
	raw, err := a.queries.OwnerReorderAlerts(r.Context(), queries.OwnerReorderAlertsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: store, BeforeID: before,
	})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var page httpapi.ReorderAlertPage
		if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 50 {
			return false
		}
		previous := int64(9007199254740992)
		if before.Valid {
			previous = before.Int64
		}
		for _, alert := range page.Items {
			if !validReorderAlert(alert, store) || alert.Id >= previous {
				return false
			}
			previous = alert.Id
		}
		return page.Next == nil || (len(page.Items) == 50 && *page.Next == previous)
	})
}

func (a *Notifications) ReadStoreReorderAlert(w http.ResponseWriter, r *http.Request, store, alert int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(alert) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadReorderAlert(r.Context(), queries.ReadReorderAlertParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: store, AlertID: alert,
	})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var result httpapi.ReorderAlert
		return json.Unmarshal(raw, &result) == nil && validReorderAlert(result, store) && result.Id == alert && result.Read
	})
}
