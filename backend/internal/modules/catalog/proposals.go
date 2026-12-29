package catalog

import (
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Catalog) proposalPage(w http.ResponseWriter, r *http.Request, store, after int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if store < 0 || (store != 0 && !httpapi.ValidSafeID(store)) || after < 0 || after > 9007199254740991 {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.CatalogueProposalPage(r.Context(), queries.CatalogueProposalPageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: pgtype.Int8{Int64: store, Valid: store != 0}, AfterID: after,
	})
	catalogueResponse(w, data, err)
}
func (a Catalog) ListStoreCatalogueProposals(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListStoreCatalogueProposalsParams) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	a.proposalPage(w, r, id, p.After)
}
func (a Catalog) ListOperatorCatalogueProposals(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorCatalogueProposalsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if p.After < 0 || p.After > 9007199254740991 {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.OperatorCatalogueProposalPage(r.Context(), queries.OperatorCatalogueProposalPageParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, AfterID: p.After, Pending: p.Pending,
	})
	catalogueResponse(w, data, err)
}
func (a Catalog) SubmitCatalogueProposal(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 32768, []string{"requestId", "scope", "title", "brand", "label", "attributes", "gtin", "categoryId"}, []string{"content"})
	key, k := f["requestId"].(string)
	request, validRequest := httpapi.ParseCanonicalUUID(key)
	scope, s := f["scope"].(string)
	title, t := f["title"].(string)
	brand, b := f["brand"].(string)
	label, l := f["label"].(string)
	code, c := f["gtin"].(string)
	attrs, at := f["attributes"].(map[string]any)
	raw, valid := parseCatalogueAttributes(attrs)
	content, contentOK := parseProductContent(f["content"], true)
	category, categoryOK := httpapi.ParseStrictInt64(f["categoryId"], 1, 9007199254740991)
	if !contentOK || !categoryOK || !ok || !k || !validRequest || !s || (scope != "shared" && scope != "store") ||
		!t || title == "" || !httpapi.ValidTextField(title, 120) || !b || !httpapi.ValidTextField(brand, 120) ||
		!l || label == "" || !httpapi.ValidTextField(label, 120) || !c || (code != "" && !validGTIN(code)) || !at || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.SubmitCatalogueProposalContent(r.Context(), queries.SubmitCatalogueProposalContentParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id, RequestID: pgtype.UUID{Bytes: request, Valid: true},
		Scope: scope, Title: title, Brand: brand, Label: label, Attributes: raw, Gtin: code, CategoryID: category, Content: content,
	})
	catalogueResponse(w, data, err)
}
func (a Catalog) ResolveCatalogueProposal(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 2048, "action", "variantId", "note")
	action, aok := f["action"].(string)
	variant, vok := httpapi.ParseStrictInt64(f["variantId"], 0, 9007199254740991)
	note, nok := f["note"].(string)
	if !ok || !aok || (action != "create" && action != "link" && action != "reject") || !vok ||
		(action == "link" && variant == 0) || (action != "link" && variant != 0) || !nok || !httpapi.ValidTextField(note, 500) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.ResolveCatalogueProposal(r.Context(), queries.ResolveCatalogueProposalParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, ProposalID: id, Action: action, Variant: variant, Note: note,
	})
	catalogueResponse(w, data, err)
}

func (a Catalog) ListCatalogueProposalCandidates(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListCatalogueProposalCandidatesParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || p.After < 0 || p.After > 9007199254740991 || !httpapi.ValidTextField(p.Q, 120) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.CatalogueProposalCandidates(r.Context(), queries.CatalogueProposalCandidatesParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, ProposalID: id, Term: p.Q, AfterID: p.After,
	})
	catalogueResponse(w, data, err)
}

func (a Catalog) RequestCataloguePromotion(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 2048, "requestId", "variantId", "consent", "revision")
	key, k := f["requestId"].(string)
	request, validRequest := httpapi.ParseCanonicalUUID(key)
	variant, v := httpapi.ParseStrictInt64(f["variantId"], 1, 9007199254740991)
	consent, c := f["consent"].(bool)
	revision, revOK := parseCatalogueRevision(f["revision"])
	if !revOK || !ok || !k || !validRequest || !v || !c || !consent {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.RequestCataloguePromotion(r.Context(), queries.RequestCataloguePromotionParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id, RequestID: pgtype.UUID{Bytes: request, Valid: true},
		VariantID: variant, Consent: consent, Expected: revision,
	})
	catalogueResponse(w, data, err)
}
