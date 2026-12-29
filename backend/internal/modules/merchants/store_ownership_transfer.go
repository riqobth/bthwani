package merchants

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	openapi_types "github.com/oapi-codegen/runtime/types"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var transferReceiptFields = []string{"requestId", "storeId", "fromMerchantId", "toMerchantId", "revision", "actorPersonId", "recordedAt", "fromVerificationRef", "fromConsentRef", "toVerificationRef", "toConsentRef", "obligationsReviewRef", "reason"}
var transferEvidenceFields = []string{"fromVerificationRef", "fromConsentRef", "toVerificationRef", "toConsentRef", "obligationsReviewRef"}

func validTransferReceipt(v httpapi.StoreOwnershipTransferReceipt, id int64) bool {
	rev, ok := preparationRevision(v.Revision)
	return ok && rev > 0 && v.StoreId == id && httpapi.ValidSafeID(v.FromMerchantId) && httpapi.ValidSafeID(v.ToMerchantId) &&
		v.FromMerchantId != v.ToMerchantId && httpapi.ValidSafeID(v.ActorPersonId) && !v.RecordedAt.IsZero() &&
		v.RequestId != [16]byte{} && v.FromVerificationRef != [16]byte{} && v.FromConsentRef != [16]byte{} &&
		v.ToVerificationRef != [16]byte{} && v.ToConsentRef != [16]byte{} && v.ObligationsReviewRef != [16]byte{} && validSuspensionReason(v.Reason)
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
			rev, ok := preparationRevision(v.Revision)
			return ok && v.StoreId == id && httpapi.ValidSafeID(v.OwnerMerchantId) && v.Blockers != nil &&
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
	raw, err := a.queries.StoreOwnershipReceipt(r.Context(), queries.StoreOwnershipReceiptParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, RequestKey: pgtype.UUID{Bytes: key, Valid: true}})
	writeThresholdResult(w, raw, err, transferReceiptFields, nil, func(v httpapi.StoreOwnershipTransferReceipt) bool {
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
	names := append([]string{"requestId", "revision", "fromMerchantId", "toMerchantId", "reason"}, transferEvidenceFields...)
	f, ok := httpapi.DecodeObjectFields(r.Body, 1100000, names...)
	key, kOK := httpapi.ParseCanonicalUUID(f["requestId"])
	revText, _ := f["revision"].(string)
	rev, revOK := preparationRevision(revText)
	from, fOK := httpapi.ParseStrictInt64(f["fromMerchantId"], 1, maxThresholdInteger)
	to, tOK := httpapi.ParseStrictInt64(f["toMerchantId"], 1, maxThresholdInteger)
	reason, rOK := f["reason"].(string)
	evidence := map[string]string{}
	for _, name := range transferEvidenceFields {
		ref, valid := httpapi.ParseCanonicalUUID(f[name])
		if !valid {
			ok = false
		}
		evidence[name] = ref.String()
	}
	if !ok || !kOK || !revOK || rev >= maxThresholdInteger || !fOK || !tOK || from == to || !rOK || !validSuspensionReason(reason) {
		httpapi.WriteError(w, 400)
		return
	}
	encoded, err := json.Marshal(evidence)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	raw, err := a.queries.TransferStoreOwnership(r.Context(), queries.TransferStoreOwnershipParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, RequestKey: pgtype.UUID{Bytes: key, Valid: true},
		Expected: rev, FromMerchant: from, ToMerchant: to, Evidence: string(encoded), Reason: reason})
	writeThresholdResult(w, raw, err, transferReceiptFields, nil, func(v httpapi.StoreOwnershipTransferReceipt) bool {
		resultRev, valid := preparationRevision(v.Revision)
		return valid && validTransferReceipt(v, id) && v.RequestId == [16]byte(key) && v.FromMerchantId == from && v.ToMerchantId == to && resultRev == rev+1 && v.Reason == reason &&
			v.FromVerificationRef.String() == evidence["fromVerificationRef"] && v.FromConsentRef.String() == evidence["fromConsentRef"] &&
			v.ToVerificationRef.String() == evidence["toVerificationRef"] && v.ToConsentRef.String() == evidence["toConsentRef"] &&
			v.ObligationsReviewRef.String() == evidence["obligationsReviewRef"]
	})
}

var transferProposalFields = []string{"requestId", "storeId", "storeName", "revision", "fromMerchantId", "toMerchantId",
	"fromVerificationRef", "toVerificationRef", "obligationsReviewRef", "obligationsSnapshot", "reason", "verifiedByPersonId", "createdAt", "fromConsentRef", "toConsentRef"}

func validTransferProposal(v httpapi.StoreOwnershipTransferProposal) bool {
	_, ok := preparationRevision(v.Revision)
	return ok && httpapi.ValidSafeID(v.StoreId) && v.RequestId != [16]byte{} && httpapi.ValidSafeID(v.FromMerchantId) &&
		httpapi.ValidSafeID(v.ToMerchantId) && v.FromMerchantId != v.ToMerchantId &&
		v.FromVerificationRef != [16]byte{} && v.ToVerificationRef != [16]byte{} &&
		v.ObligationsReviewRef != [16]byte{} && httpapi.ValidSafeID(v.VerifiedByPersonId) &&
		len(v.StoreName) > 0 && !v.CreatedAt.IsZero() && len(v.ObligationsSnapshot) > 0 && json.Valid([]byte(v.ObligationsSnapshot)) && validSuspensionReason(v.Reason) &&
		(v.FromConsentRef == nil || *v.FromConsentRef != [16]byte{}) &&
		(v.ToConsentRef == nil || *v.ToConsentRef != [16]byte{})
}

func writeTransferProposal(w http.ResponseWriter, raw []byte, err error, id int64, key openapi_types.UUID) {
	writeThresholdResult(w, raw, err, transferProposalFields, map[string]bool{"fromConsentRef": true, "toConsentRef": true},
		func(v httpapi.StoreOwnershipTransferProposal) bool {
			return validTransferProposal(v) && (id == 0 || v.StoreId == id) && (key == [16]byte{} || v.RequestId == key)
		})
}

func (a Merchants) ProposeStoreOwnershipTransfer(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 1100000, "requestId", "revision", "fromMerchantId", "toMerchantId", "fromVerificationRef", "toVerificationRef", "obligationsReviewRef", "reason", "obligationsSnapshot")
	key, kOK := httpapi.ParseCanonicalUUID(f["requestId"])
	revText, _ := f["revision"].(string)
	rev, revOK := preparationRevision(revText)
	from, fOK := httpapi.ParseStrictInt64(f["fromMerchantId"], 1, maxThresholdInteger)
	to, tOK := httpapi.ParseStrictInt64(f["toMerchantId"], 1, maxThresholdInteger)
	fr, frOK := httpapi.ParseCanonicalUUID(f["fromVerificationRef"])
	tr, trOK := httpapi.ParseCanonicalUUID(f["toVerificationRef"])
	ob, obOK := httpapi.ParseCanonicalUUID(f["obligationsReviewRef"])
	reason, rOK := f["reason"].(string)
	snapshot, sOK := f["obligationsSnapshot"].(string)
	if !ok || !kOK || !revOK || rev >= maxThresholdInteger || !fOK || !tOK || from == to || !frOK || !trOK || !obOK || !rOK || !sOK || len(snapshot) > 1000000 || !json.Valid([]byte(snapshot)) || !validSuspensionReason(reason) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ProposeStoreTransfer(r.Context(), queries.ProposeStoreTransferParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, RequestKey: pgtype.UUID{Bytes: key, Valid: true}, Expected: rev,
		FromMerchant: from, ToMerchant: to, FromRef: pgtype.UUID{Bytes: fr, Valid: true}, ToRef: pgtype.UUID{Bytes: tr, Valid: true},
		ObligationsRef: pgtype.UUID{Bytes: ob, Valid: true}, Reason: reason, Snapshot: snapshot})
	writeTransferProposal(w, raw, err, id, openapi_types.UUID(key))
}

func (a Merchants) GetStoreOwnershipTransferProposal(w http.ResponseWriter, r *http.Request, id int64, key openapi_types.UUID) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || key == [16]byte{} || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorTransferProposal(r.Context(), queries.OperatorTransferProposalParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, RequestKey: pgtype.UUID{Bytes: key, Valid: true}})
	writeTransferProposal(w, raw, err, id, key)
}

func (a Merchants) GetMerchantStoreOwnershipTransferProposal(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.MerchantTransferProposal(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	writeTransferProposal(w, raw, err, 0, openapi_types.UUID{})
}

func (a Merchants) ConsentStoreOwnershipTransfer(w http.ResponseWriter, r *http.Request, key openapi_types.UUID) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if key == [16]byte{} || len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 1024, "accept")
	accept, aOK := f["accept"].(bool)
	if !ok || !aOK || !accept {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ConsentStoreTransfer(r.Context(), queries.ConsentStoreTransferParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestKey: pgtype.UUID{Bytes: key, Valid: true}})
	writeTransferProposal(w, raw, err, 0, key)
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
	raw, err := a.queries.TransferObligationsPreview(r.Context(), queries.TransferObligationsPreviewParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id})
	writeThresholdResult(w, raw, err, []string{"storeId", "revision", "obligationsSnapshot"}, nil,
		func(v httpapi.StoreOwnershipTransferObligations) bool {
			_, ok := preparationRevision(v.Revision)
			return ok && v.StoreId == id && len(v.ObligationsSnapshot) > 0 && json.Valid([]byte(v.ObligationsSnapshot))
		})
}
