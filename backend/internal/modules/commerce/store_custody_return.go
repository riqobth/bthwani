package commerce

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validCustodyReturnReceipt(v *httpapi.StoreCustodyReturnReceipt, order, store int64, action string) bool {
	return v != nil && v.OrderId == order && httpapi.ValidSafeID(v.StoreId) &&
		(store == 0 || v.StoreId == store) && httpapi.ValidSafeID(v.Revision) &&
		httpapi.ValidSafeID(v.ActorId) && v.RequestId != uuid.Nil && string(v.Action) == action &&
		v.Reason != "" && httpapi.ValidTextField(v.Reason, 1000) && !v.CreatedAt.IsZero()
}

func validCustodyReturn(v httpapi.StoreCustodyReturn, order, store int64) bool {
	if v.OrderId != order || !httpapi.ValidSafeID(v.Revision) {
		return false
	}
	switch v.State {
	case "none":
		return v.Request == nil && v.Confirmation == nil
	case "requested", "returned":
		if !validCustodyReturnReceipt(v.Request, order, store, "request") || v.Request.Revision > v.Revision {
			return false
		}
		if v.State == "requested" {
			return v.Confirmation == nil
		}
		return validCustodyReturnReceipt(v.Confirmation, order, v.Request.StoreId, "confirm") &&
			v.Confirmation.Revision > v.Request.Revision && v.Confirmation.Revision <= v.Revision &&
			v.Confirmation.RequestId != v.Request.RequestId
	}
	return false
}

func (a Commerce) readStoreCustodyReturn(w http.ResponseWriter, r *http.Request, order, store int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(order) || (store != 0 && !httpapi.ValidSafeID(store)) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadStoreCustodyReturn(r.Context(), queries.ReadStoreCustodyReturnParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: order,
		TargetStore: pgtype.Int8{Int64: store, Valid: store != 0},
	})
	writeSafetyResult(w, raw, err, 5, func(v httpapi.StoreCustodyReturn) bool { return validCustodyReturn(v, order, store) })
}

func (a Commerce) commandStoreCustodyReturn(w http.ResponseWriter, r *http.Request, order, store int64, action string) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	f, valid := httpapi.DecodeObjectFields(r.Body, 8192, "requestId", "expectedRevision", "action", "reason")
	key, _ := f["requestId"].(string)
	request, keyOK := httpapi.ParseCanonicalUUID(key)
	revision, revisionOK := httpapi.ParseStrictInt64(f["expectedRevision"], 1, 9007199254740990)
	inputAction, _ := f["action"].(string)
	reason, _ := f["reason"].(string)
	if !httpapi.ValidSafeID(order) || (store != 0 && !httpapi.ValidSafeID(store)) || len(r.URL.Query()) != 0 ||
		!httpapi.ValidJSONContentType(r) || !valid || !keyOK || !revisionOK || inputAction != action ||
		reason == "" || !httpapi.ValidTextField(reason, 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CommandStoreCustodyReturn(r.Context(), queries.CommandStoreCustodyReturnParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: order,
		TargetStore: pgtype.Int8{Int64: store, Valid: store != 0}, Expected: revision,
		RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Action: action, Reason: reason,
	})
	writeSafetyResult(w, raw, err, 8, func(v httpapi.StoreCustodyReturnReceipt) bool {
		return validCustodyReturnReceipt(&v, order, store, action) &&
			v.Revision == revision+1 && v.RequestId == request && v.Reason == reason
	})
}

func (a Commerce) GetCaptainStoreCustodyReturn(w http.ResponseWriter, r *http.Request, id int64) {
	a.readStoreCustodyReturn(w, r, id, 0)
}
func (a Commerce) CommandCaptainStoreCustodyReturn(w http.ResponseWriter, r *http.Request, id int64) {
	a.commandStoreCustodyReturn(w, r, id, 0, "request")
}
func (a Commerce) GetMerchantStoreCustodyReturn(w http.ResponseWriter, r *http.Request, id, orderID int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	a.readStoreCustodyReturn(w, r, orderID, id)
}
func (a Commerce) CommandMerchantStoreCustodyReturn(w http.ResponseWriter, r *http.Request, id, orderID int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	a.commandStoreCustodyReturn(w, r, orderID, id, "confirm")
}
