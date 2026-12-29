package catalog

import (
	"bytes"
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validOfferPreparationNote(s httpapi.OfferPreparationNote, store, item int64) bool {
	return s.StoreId == store && s.ItemId == item && httpapi.ValidProductReportVersion(s.IdentityVersion) &&
		s.Revision >= 0 && s.Revision <= 9007199254740991 && (s.Revision != 0 || !s.Enabled && !s.Stale) && (!s.Stale || !s.Enabled)
}

func validOfferPreparationNoteState(s httpapi.OfferPreparationNoteState, store, item int64) bool {
	return validOfferPreparationNote(httpapi.OfferPreparationNote{StoreId: s.StoreId, ItemId: s.ItemId, IdentityVersion: s.IdentityVersion, Revision: s.Revision, Enabled: s.Enabled, Stale: s.Stale}, store, item) && validCatalogOfferIdentity(s.Identity)
}

func (a Catalog) GetStoreOfferPreparationNote(w http.ResponseWriter, r *http.Request, store, item int64, _ httpapi.GetStoreOfferPreparationNoteParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OwnerOfferPreparationNote(r.Context(), queries.OwnerOfferPreparationNoteParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, Target: item})
	reportResponse(w, raw, err, func(s httpapi.OfferPreparationNoteState) bool { return validOfferPreparationNoteState(s, store, item) })
}

func (a Catalog) SaveStoreOfferPreparationNote(w http.ResponseWriter, r *http.Request, store, item int64, _ httpapi.SaveStoreOfferPreparationNoteParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(item) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, ok := httpapi.ReadJSONObject(r, 2048)
	var fields map[string]json.RawMessage
	if !ok || json.Unmarshal(raw, &fields) != nil || len(fields) != 4 || fields["requestId"] == nil ||
		fields["expectedRevision"] == nil || fields["identityVersion"] == nil || fields["enabled"] == nil {
		httpapi.WriteError(w, 400)
		return
	}
	var input httpapi.SaveOfferPreparationNoteInput
	if json.Unmarshal(raw, &input) != nil || bytes.Equal(bytes.TrimSpace(fields["enabled"]), []byte("null")) ||
		bytes.Equal(bytes.TrimSpace(fields["expectedRevision"]), []byte("null")) ||
		!httpapi.ValidProductReportVersion(input.IdentityVersion) || input.ExpectedRevision < 0 || input.ExpectedRevision > 9007199254740990 {
		httpapi.WriteError(w, 400)
		return
	}
	var request string
	if json.Unmarshal(fields["requestId"], &request) != nil {
		httpapi.WriteError(w, 400)
		return
	}
	key, valid := httpapi.ParseCanonicalUUID(request)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	result, err := a.queries.SaveOfferPreparationNote(r.Context(), queries.SaveOfferPreparationNoteParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, Target: item, Key: pgtype.UUID{Bytes: key, Valid: true},
		Expected: input.ExpectedRevision, Version: input.IdentityVersion, Enabled: input.Enabled})
	reportResponse(w, result, err, func(s httpapi.OfferPreparationNote) bool {
		return validOfferPreparationNote(s, store, item) && s.Revision == input.ExpectedRevision+1 &&
			s.IdentityVersion == input.IdentityVersion && s.Enabled == input.Enabled && !s.Stale
	})
}
