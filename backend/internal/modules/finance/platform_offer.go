package finance

import (
	"encoding/json"
	"io"
	"net/http"
	"regexp"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var platformOfferCode = regexp.MustCompile(`^[A-Z0-9_-]{3,32}$`)

func platformSubject(subject uuid.UUID) pgtype.UUID { return pgtype.UUID{Bytes: subject, Valid: true} }

func writePlatformOfferState(w http.ResponseWriter, raw []byte, err error, id int64) {
	if !deliveryFundingResponse(w, raw, err) {
		return
	}
	var fields map[string]json.RawMessage
	var state httpapi.PlatformOfferState
	if json.Unmarshal(raw, &fields) != nil || len(fields) != 2 || fields["storeId"] == nil || fields["versions"] == nil ||
		json.Unmarshal(raw, &state) != nil || state.StoreId != id || state.Versions == nil || len(state.Versions) > 50 {
		httpapi.WriteError(w, 503)
		return
	}
	var rows []map[string]json.RawMessage
	if json.Unmarshal(fields["versions"], &rows) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	seen := map[uuid.UUID]bool{}
	for i, v := range state.Versions {
		if len(rows[i]) != 12 || v.VersionId == uuid.Nil || seen[v.VersionId] || !platformOfferCode.MatchString(v.Code) ||
			!httpapi.ValidTextField(v.Title, 80) || !httpapi.ValidCurrencyCodeSyntax(v.Currency) ||
			!v.DiscountType.Valid() || !v.State.Valid() || v.DiscountValue < 1 || v.BudgetMinor < 1 ||
			v.SpentMinor < 0 || v.SpentMinor > v.BudgetMinor || v.MinSubtotalMinor < 0 ||
			v.StartsAt.IsZero() || !v.EndsAt.After(v.StartsAt) {
			httpapi.WriteError(w, 503)
			return
		}
		seen[v.VersionId] = true
	}
	httpapi.WriteJSON(w, 200, state)
}

func (a Finance) platformOfferState(w http.ResponseWriter, r *http.Request, id int64, operator bool) {
	w.Header().Set("Cache-Control", "no-store")
	var subject uuid.UUID
	var ok bool
	if operator {
		subject, ok = a.requireOperator(w, r)
	} else {
		subject, ok = a.requireLinkedSubject(w, r)
	}
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PlatformOfferState(r.Context(), queries.PlatformOfferStateParams{
		Subject: platformSubject(subject), TargetStore: id, OperatorView: operator})
	writePlatformOfferState(w, raw, err, id)
}
func (a Finance) GetOperatorPlatformOffers(w http.ResponseWriter, r *http.Request, id int64) {
	a.platformOfferState(w, r, id, true)
}
func (a Finance) GetStorePlatformOffers(w http.ResponseWriter, r *http.Request, id int64) {
	a.platformOfferState(w, r, id, false)
}

func (a Finance) ProposeOperatorPlatformOffer(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, valid := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "code", "title", "discountType", "discountValue", "currency", "minSubtotalMinor", "budgetMinor", "startsAt", "endsAt")
	key, keyOK := httpapi.ParseCanonicalUUID(f["requestId"])
	code, cOK := f["code"].(string)
	title, tOK := f["title"].(string)
	kind, kOK := f["discountType"].(string)
	curr, curOK := f["currency"].(string)
	value, vOK := httpapi.ParseStrictInt64(f["discountValue"], 1, 9007199254740991)
	minimum, mOK := httpapi.ParseStrictInt64(f["minSubtotalMinor"], 0, 9007199254740991)
	cap, capOK := httpapi.ParseStrictInt64(f["budgetMinor"], 1, 9007199254740991)
	start, sOK := f["startsAt"].(string)
	end, eOK := f["endsAt"].(string)
	starts, se := time.Parse(time.RFC3339, start)
	ends, ee := time.Parse(time.RFC3339, end)
	if !valid || !keyOK || !cOK || !platformOfferCode.MatchString(code) || !tOK || !httpapi.ValidTextField(title, 80) || strings.TrimSpace(title) != title ||
		!kOK || (kind != "fixed_minor" && kind != "percent_bps") || !vOK || (kind == "percent_bps" && value > 10000) ||
		!curOK || !httpapi.ValidCurrencyCodeSyntax(curr) || !mOK || !capOK || !sOK || !eOK || se != nil || ee != nil || !ends.After(starts) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ProposePlatformOffer(r.Context(), queries.ProposePlatformOfferParams{Subject: platformSubject(subject), TargetStore: id,
		RequestKey: platformSubject(key), Code: code, Title: title, Kind: kind, Value: value, Curr: curr, Minimum: minimum, Cap: cap,
		Starts: pgtype.Timestamptz{Time: starts, Valid: true}, Ends: pgtype.Timestamptz{Time: ends, Valid: true}})
	if !deliveryFundingResponse(w, raw, err) {
		return
	}
	var receipt struct {
		VersionID  uuid.UUID `json:"versionId"`
		CouponID   int64     `json:"couponId"`
		CampaignID int64     `json:"campaignId"`
	}
	if json.Unmarshal(raw, &receipt) != nil || receipt.VersionID != key || !httpapi.ValidSafeID(receipt.CouponID) || !httpapi.ValidSafeID(receipt.CampaignID) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, map[string]uuid.UUID{"versionId": key})
}

func (a Finance) ConsentStorePlatformOffer(w http.ResponseWriter, r *http.Request, id int64, version uuid.UUID) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	body, err := io.ReadAll(io.LimitReader(r.Body, 1))
	if !httpapi.ValidSafeID(id) || version == uuid.Nil || len(r.URL.Query()) != 0 || err != nil || len(body) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ConsentPlatformOffer(r.Context(), queries.ConsentPlatformOfferParams{Subject: platformSubject(subject), TargetStore: id, Version: platformSubject(version)})
	writeDeliveryFundingReceipt(w, raw, err, "versionId", version)
}

func (a Finance) ActOperatorPlatformOffer(w http.ResponseWriter, r *http.Request, version uuid.UUID) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if version == uuid.Nil || len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, valid := httpapi.DecodeObjectFields(r.Body, 1024, "requestId", "enable")
	key, kOK := httpapi.ParseCanonicalUUID(f["requestId"])
	enable, eOK := f["enable"].(bool)
	if !valid || !kOK || !eOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ActPlatformOffer(r.Context(), queries.ActPlatformOfferParams{Subject: platformSubject(subject), Version: platformSubject(version), RequestKey: platformSubject(key), Enable: enable})
	writeDeliveryFundingReceipt(w, raw, err, "versionId", version)
}
