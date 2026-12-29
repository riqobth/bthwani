package notifications

import (
	"encoding/json"
	"math"
	"net/http"
	"strconv"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/notifications/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func expiryRevision(s string) (int64, bool) {
	n, err := strconv.ParseInt(s, 10, 64)
	return n, err == nil && n >= 0 && strconv.FormatInt(n, 10) == s
}

func validExpiryAlert(a httpapi.LotExpiryAlert) bool {
	return a.BalanceId != uuid.Nil && a.LotId != uuid.Nil && a.StockId != uuid.Nil &&
		httpapi.ValidSafeID(a.ItemId) && a.Title != "" && httpapi.ValidTextField(a.Title, 120) &&
		a.LocationName != "" && httpapi.ValidTextField(a.LocationName, 120) &&
		a.Unit != "" && httpapi.ValidTextField(a.Unit, 40) && a.Code != "" && httpapi.ValidTextField(a.Code, 80) &&
		a.Quantity > 0 && a.ExpiresOn.Year() >= 1900 && a.ExpiresOn.Year() <= 2090
}

func (a *Notifications) lotExpiryPreference(w http.ResponseWriter, r *http.Request, store int64, writing bool) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) {
		httpapi.WriteError(w, 400)
		return
	}
	params := queries.LotExpiryPreferenceParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: store, Writing: writing}
	if writing {
		if !httpapi.ValidJSONContentType(r) {
			httpapi.WriteError(w, 400)
			return
		}
		fields, valid := httpapi.DecodeNullableObjectFields(r.Body, 4096, []string{"days"}, "revision", "days")
		revision, revOK := fields["revision"].(string)
		n, validRev := expiryRevision(revision)
		if !valid || !revOK || !validRev || n == math.MaxInt64 {
			httpapi.WriteError(w, 400)
			return
		}
		params.Expected = n
		if fields["days"] != nil {
			days, valid := httpapi.ParseStrictInt32(fields["days"], 1, 90)
			if !valid {
				httpapi.WriteError(w, 400)
				return
			}
			params.Days = pgtype.Int4{Int32: days, Valid: true}
		}
	}
	raw, err := a.queries.LotExpiryPreference(r.Context(), params)
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var p httpapi.LotExpiryPreference
		if json.Unmarshal(raw, &p) != nil {
			return false
		}
		rev, valid := expiryRevision(p.Revision)
		if !valid || (p.Days != nil && (*p.Days < 1 || *p.Days > 90)) {
			return false
		}
		if writing {
			return rev == params.Expected+1 && ((p.Days != nil) == params.Days.Valid) &&
				(p.Days == nil || *p.Days == int(params.Days.Int32))
		}
		return true
	})
}
func (a *Notifications) GetStoreLotExpiryPreference(w http.ResponseWriter, r *http.Request, store int64) {
	a.lotExpiryPreference(w, r, store, false)
}
func (a *Notifications) SetStoreLotExpiryPreference(w http.ResponseWriter, r *http.Request, store int64) {
	a.lotExpiryPreference(w, r, store, true)
}

func (a *Notifications) ListStoreLotExpiryAlerts(w http.ResponseWriter, r *http.Request, store int64, p httpapi.ListStoreLotExpiryAlertsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || len(r.URL.Query()["after"]) > 1 || (p.After != nil && *p.After == uuid.Nil) {
		httpapi.WriteError(w, 400)
		return
	}
	var after pgtype.UUID
	if p.After != nil {
		after = pgtype.UUID{Bytes: *p.After, Valid: true}
	}
	raw, err := a.queries.LotExpiryAlerts(r.Context(), queries.LotExpiryAlertsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: store, AfterID: after})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var page httpapi.LotExpiryAlertPage
		if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 50 {
			return false
		}
		previous := ""
		if p.After != nil {
			previous = p.After.String()
		}
		for _, item := range page.Items {
			if !validExpiryAlert(item) || item.BalanceId.String() <= previous {
				return false
			}
			previous = item.BalanceId.String()
		}
		return page.Next == nil || (len(page.Items) == 50 && page.Next.String() == previous)
	})
}

func (a *Notifications) ReadStoreLotExpiryAlert(w http.ResponseWriter, r *http.Request, store int64, balance uuid.UUID, p httpapi.ReadStoreLotExpiryAlertParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || balance == uuid.Nil || len(r.URL.Query()["expiry"]) != 1 || p.Expiry.Year() < 1900 || p.Expiry.Year() > 2090 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadLotExpiryAlert(r.Context(), queries.ReadLotExpiryAlertParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: store, BalanceID: pgtype.UUID{Bytes: balance, Valid: true},
		Expiry: pgtype.Date{Time: p.Expiry.Time, Valid: true, InfinityModifier: pgtype.Finite}})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var result httpapi.LotExpiryAlert
		return json.Unmarshal(raw, &result) == nil && validExpiryAlert(result) && result.BalanceId == balance &&
			result.Read && result.ExpiresOn.Format(time.DateOnly) == p.Expiry.Format(time.DateOnly)
	})
}
