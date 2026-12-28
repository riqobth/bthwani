package notifications

import (
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/notifications/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validOfferPriceAlert(a httpapi.OfferPriceAlert) bool {
	base := httpapi.OfferAlert{ItemId: a.ItemId, StoreId: a.StoreId, Title: a.Title, Measured: a.Measured,
		Withdrawn: a.Withdrawn, Subscribed: a.Subscribed, Notified: a.Notified, Read: a.Read}
	if !validOfferAlert(base) || a.ReferencePriceMinor < 0 || a.ReferencePriceMinor > 9007199254740991 ||
		(a.Subscribed && a.ReferencePriceMinor == 0) || !httpapi.ValidTextField(a.ReferenceUnit, 40) ||
		len(a.ReferenceCurrency) != 3 || a.Notified != (a.NotifiedPriceMinor != nil) {
		return false
	}
	for _, c := range a.ReferenceCurrency {
		if c < 'A' || c > 'Z' {
			return false
		}
	}
	return a.NotifiedPriceMinor == nil || (*a.NotifiedPriceMinor >= 0 && *a.NotifiedPriceMinor < a.ReferencePriceMinor)
}

func (a *Notifications) offerPriceAlert(w http.ResponseWriter, r *http.Request, id int64, desired pgtype.Bool, read bool) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OfferPriceAlert(r.Context(), queries.OfferPriceAlertParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Desired: desired, MarkRead: read})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var alert httpapi.OfferPriceAlert
		return json.Unmarshal(raw, &alert) == nil && validOfferPriceAlert(alert) && alert.ItemId == id &&
			(!desired.Valid || alert.Subscribed == desired.Bool) && (!read || alert.Read)
	})
}

func (a *Notifications) GetOfferPriceAlert(w http.ResponseWriter, r *http.Request, id int64) {
	a.offerPriceAlert(w, r, id, pgtype.Bool{}, false)
}
func (a *Notifications) SaveOfferPriceAlert(w http.ResponseWriter, r *http.Request, id int64) {
	a.offerPriceAlert(w, r, id, pgtype.Bool{Bool: true, Valid: true}, false)
}
func (a *Notifications) RemoveOfferPriceAlert(w http.ResponseWriter, r *http.Request, id int64) {
	a.offerPriceAlert(w, r, id, pgtype.Bool{Bool: false, Valid: true}, false)
}
func (a *Notifications) ReadOfferPriceAlert(w http.ResponseWriter, r *http.Request, id int64) {
	a.offerPriceAlert(w, r, id, pgtype.Bool{}, true)
}
func (a *Notifications) ListOfferPriceAlerts(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.OfferPriceAlertList(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var alerts httpapi.OfferPriceAlertList
		if json.Unmarshal(raw, &alerts) != nil || alerts == nil || len(alerts) > 100 {
			return false
		}
		for i, alert := range alerts {
			if !validOfferPriceAlert(alert) || !alert.Subscribed || (i > 0 && alerts[i-1].ItemId <= alert.ItemId) {
				return false
			}
		}
		return true
	})
}

func parsePreferenceRevision(value string) (int64, bool) {
	revision, err := strconv.ParseInt(value, 10, 64)
	return revision, err == nil && revision >= 0 && revision < 9223372036854775807 && strconv.FormatInt(revision, 10) == value
}
func writeCustomerPreferences(w http.ResponseWriter, raw []byte, err error) {
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var p httpapi.CustomerNotificationPreferences
		if json.Unmarshal(raw, &p) != nil {
			return false
		}
		_, ok := parsePreferenceRevision(p.Revision)
		return ok
	})
}
func (a *Notifications) GetCustomerNotificationPreferences(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.CustomerPreferences(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	writeCustomerPreferences(w, raw, err)
}
func (a *Notifications) UpdateCustomerNotificationPreferences(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 2048, "offerAlertsEnabled", "storeMarketingEnabled", "revision")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	enabled, enabledOK := fields["offerAlertsEnabled"].(bool)
	marketing, marketingOK := fields["storeMarketingEnabled"].(bool)
	revision, revisionOK := fields["revision"].(string)
	expected, valid := parsePreferenceRevision(revision)
	if !enabledOK || !marketingOK || !revisionOK || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SetCustomerPreferences(r.Context(), queries.SetCustomerPreferencesParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Expected: expected, OfferEnabled: enabled, MarketingEnabled: marketing})
	writeCustomerPreferences(w, raw, err)
}
