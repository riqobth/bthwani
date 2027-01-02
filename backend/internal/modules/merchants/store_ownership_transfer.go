package merchants

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	openapi_types "github.com/oapi-codegen/runtime/types"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var transferReceiptFields = []string{"requestId", "storeId", "fromMerchantId", "toMerchantId", "revision", "actorPersonId", "recordedAt", "fromVerificationRef", "fromConsentRef", "toVerificationRef", "toConsentRef", "obligationsReviewRef", "reason", "operatorConfirmed", "obligationsSnapshot"}
var nullableTransferReceiptFields = map[string]bool{"fromVerificationRef": true, "fromConsentRef": true, "toVerificationRef": true, "toConsentRef": true, "obligationsReviewRef": true, "operatorConfirmed": true, "obligationsSnapshot": true}

func validTransferReceipt(v httpapi.StoreOwnershipTransferReceipt, id int64) bool {
	rev, ok := preparationRevision(v.Revision)
	if !ok || rev < 1 || v.StoreId != id || !httpapi.ValidSafeID(v.FromMerchantId) || !httpapi.ValidSafeID(v.ToMerchantId) ||
		v.FromMerchantId == v.ToMerchantId || !httpapi.ValidSafeID(v.ActorPersonId) || v.RecordedAt.IsZero() ||
		v.RequestId == [16]byte{} || !validSuspensionReason(v.Reason) {
		return false
	}
	legacy := v.FromVerificationRef != nil && v.FromConsentRef != nil && v.ToVerificationRef != nil && v.ToConsentRef != nil && v.ObligationsReviewRef != nil &&
		*v.FromVerificationRef != [16]byte{} && *v.FromConsentRef != [16]byte{} && *v.ToVerificationRef != [16]byte{} && *v.ToConsentRef != [16]byte{} && *v.ObligationsReviewRef != [16]byte{}
	direct := v.OperatorConfirmed != nil && *v.OperatorConfirmed && v.ObligationsSnapshot != nil && json.Valid([]byte(*v.ObligationsSnapshot))
	return legacy || direct
}

func (a Merchants) GetStoreOwnershipTransfer(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreOwnershipStatus(r.Context(), queries.StoreOwnershipStatusParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id})
	writeThresholdResult(w, raw, err, []string{"storeId", "ownerMerchantId", "revision", "blockers", "lastReceipt"}, map[string]bool{"lastReceipt": true},
		func(v httpapi.StoreOwnershipTransferStatus) bool {
			rev, valid := preparationRevision(v.Revision)
			return valid && v.StoreId == id && httpapi.ValidSafeID(v.OwnerMerchantId) && v.Blockers != nil &&
				((rev == 0 && v.LastReceipt == nil) || (rev > 0 && v.LastReceipt != nil && validTransferReceipt(*v.LastReceipt, id) && v.LastReceipt.Revision == v.Revision))
		})
}

func (a Merchants) GetStoreOwnershipTransferReceipt(w http.ResponseWriter, r *http.Request, id int64, key openapi_types.UUID) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || key == [16]byte{} || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreOwnershipReceipt(r.Context(), queries.StoreOwnershipReceiptParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, RequestKey: pgtype.UUID{Bytes: key, Valid: true}})
	writeThresholdResult(w, raw, err, transferReceiptFields, nullableTransferReceiptFields, func(v httpapi.StoreOwnershipTransferReceipt) bool {
		return validTransferReceipt(v, id) && v.RequestId == key
	})
}

func (a Merchants) TransferStoreOwnership(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 1100000, "requestId", "revision", "fromMerchantId", "toMerchantId", "operatorConfirmed", "obligationsSnapshot", "reason")
	key, kOK := httpapi.ParseCanonicalUUID(f["requestId"])
	revText, _ := f["revision"].(string)
	rev, revOK := preparationRevision(revText)
	from, fOK := httpapi.ParseStrictInt64(f["fromMerchantId"], 1, maxThresholdInteger)
	to, tOK := httpapi.ParseStrictInt64(f["toMerchantId"], 1, maxThresholdInteger)
	confirmed, cOK := f["operatorConfirmed"].(bool)
	snapshot, sOK := f["obligationsSnapshot"].(string)
	reason, rOK := f["reason"].(string)
	if !ok || !kOK || !revOK || rev >= maxThresholdInteger || !fOK || !tOK || from == to || !cOK || !confirmed || !sOK || len(snapshot) > 1000000 || !json.Valid([]byte(snapshot)) || !rOK || !validSuspensionReason(reason) {
		httpapi.WriteError(w, 400)
		return
	}
	encoded, err := json.Marshal(map[string]any{"operatorConfirmed": true, "obligationsSnapshot": snapshot})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	raw, err := a.queries.TransferStoreOwnership(r.Context(), queries.TransferStoreOwnershipParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, RequestKey: pgtype.UUID{Bytes: key, Valid: true}, Expected: rev, FromMerchant: from, ToMerchant: to, Evidence: string(encoded), Reason: reason})
	writeThresholdResult(w, raw, err, transferReceiptFields, nullableTransferReceiptFields, func(v httpapi.StoreOwnershipTransferReceipt) bool {
		resultRev, valid := preparationRevision(v.Revision)
		return valid && validTransferReceipt(v, id) && v.RequestId == [16]byte(key) && v.FromMerchantId == from && v.ToMerchantId == to && resultRev == rev+1 && v.Reason == reason &&
			v.OperatorConfirmed != nil && *v.OperatorConfirmed && v.ObligationsSnapshot != nil && *v.ObligationsSnapshot == snapshot
	})
}

func (a Merchants) GetStoreOwnershipTransferObligations(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.TransferObligationsPreview(r.Context(), queries.TransferObligationsPreviewParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id})
	writeThresholdResult(w, raw, err, []string{"storeId", "revision", "obligationsSnapshot"}, nil, func(v httpapi.StoreOwnershipTransferObligations) bool {
		_, valid := preparationRevision(v.Revision)
		return valid && v.StoreId == id && len(v.ObligationsSnapshot) > 0 && json.Valid([]byte(v.ObligationsSnapshot))
	})
}
