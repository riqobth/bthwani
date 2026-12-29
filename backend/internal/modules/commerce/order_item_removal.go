package commerce

import (
	"encoding/json"
	"net/http"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func itemRemovalRevision(v any) (int64, bool) {
	s, ok := v.(string)
	if !ok || len(s) == 0 || len(s) > 19 || s[0] == '0' {
		return 0, false
	}
	n, err := strconv.ParseInt(s, 10, 64)
	return n, err == nil && n > 0 && strconv.FormatInt(n, 10) == s
}

func itemRemovalFields(raw json.RawMessage, keys ...string) (map[string]json.RawMessage, bool) {
	var fields map[string]json.RawMessage
	if json.Unmarshal(raw, &fields) != nil || len(fields) != len(keys) {
		return nil, false
	}
	for _, key := range keys {
		if _, ok := fields[key]; !ok {
			return nil, false
		}
	}
	return fields, true
}

func validItemRemovalReason(s string) bool {
	return utf8.ValidString(s) && utf8.RuneCountInString(s) >= 1 && utf8.RuneCountInString(s) <= 240 &&
		strings.TrimSpace(s) == s && !strings.ContainsFunc(s, unicode.IsControl)
}

func writeItemRemoval(w http.ResponseWriter, raw []byte, err error, order int64, allowNull bool) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		if httpapi.PGCode(err) == "BS002" {
			httpapi.WriteError(w, 409)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	case "null":
		if allowNull {
			httpapi.WriteJSON(w, 200, nil)
			return
		}
	}
	fields, ok := itemRemovalFields(raw, "proposalId", "orderId", "expectedRevision", "itemIds", "reason", "state", "resultRevision", "quote")
	if !ok {
		httpapi.WriteError(w, 503)
		return
	}
	_, quoteOK := itemRemovalFields(fields["quote"], "currentTotalMinor", "newTotalMinor", "subtotalMinor", "discountMinor", "currency",
		"currentWalletMinor", "newWalletMinor", "currentCashMinor", "newCashMinor", "walletReleaseMinor")
	var p httpapi.OrderItemRemoval
	if !quoteOK || json.Unmarshal(raw, &p) != nil || p.OrderId != order || !validItemRemovalReason(p.Reason) ||
		len(p.ItemIds) < 1 || len(p.ItemIds) > 100 || p.ProposalId.String() == "00000000-0000-0000-0000-000000000000" {
		httpapi.WriteError(w, 503)
		return
	}
	rev, valid := itemRemovalRevision(p.ExpectedRevision)
	if !valid || (p.State != "pending" && p.State != "stale" && p.State != "accepted" && p.State != "rejected") {
		httpapi.WriteError(w, 503)
		return
	}
	if p.State == "accepted" || p.State == "rejected" {
		if p.ResultRevision == nil {
			httpapi.WriteError(w, 503)
			return
		}
		result, valid := itemRemovalRevision(*p.ResultRevision)
		if !valid || (p.State == "accepted" && (rev == 9223372036854775807 || result != rev+1)) || (p.State == "rejected" && result != rev) {
			httpapi.WriteError(w, 503)
			return
		}
	} else if p.ResultRevision != nil {
		httpapi.WriteError(w, 503)
		return
	}
	for i, id := range p.ItemIds {
		if !httpapi.ValidSafeID(id) || (i > 0 && p.ItemIds[i-1] >= id) {
			httpapi.WriteError(w, 503)
			return
		}
	}
	q := p.Quote
	amounts := []int64{q.CurrentTotalMinor, q.NewTotalMinor, q.SubtotalMinor, q.DiscountMinor, q.CurrentWalletMinor, q.NewWalletMinor, q.CurrentCashMinor, q.NewCashMinor, q.WalletReleaseMinor}
	for _, amount := range amounts {
		if amount < 0 || amount > 9007199254740991 {
			httpapi.WriteError(w, 503)
			return
		}
	}
	if len(q.Currency) != 3 || q.Currency != strings.ToUpper(q.Currency) ||
		q.CurrentTotalMinor != q.CurrentWalletMinor+q.CurrentCashMinor ||
		q.NewTotalMinor != q.NewWalletMinor+q.NewCashMinor ||
		q.NewTotalMinor > q.CurrentTotalMinor || q.NewWalletMinor > q.CurrentWalletMinor ||
		q.NewCashMinor > q.CurrentCashMinor || (q.WalletReleaseMinor != 0 && q.WalletReleaseMinor != q.CurrentWalletMinor-q.NewWalletMinor) {
		httpapi.WriteError(w, 503)
		return
	}
	for _, c := range q.Currency {
		if c < 'A' || c > 'Z' {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, p)
}

func (a Commerce) readItemRemoval(w http.ResponseWriter, r *http.Request, order int64, store *int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(order) || (store != nil && !httpapi.ValidSafeID(*store)) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	var targetStore pgtype.Int8
	if store != nil {
		targetStore = pgtype.Int8{Int64: *store, Valid: true}
	}
	raw, err := a.queries.ReadOrderItemRemoval(r.Context(), queries.ReadOrderItemRemovalParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: order, TargetStore: targetStore,
	})
	writeItemRemoval(w, raw, err, order, true)
}

func (a Commerce) ReadCustomerOrderItemRemoval(w http.ResponseWriter, r *http.Request, id int64) {
	a.readItemRemoval(w, r, id, nil)
}

func (a Commerce) ReadMerchantOrderItemRemoval(w http.ResponseWriter, r *http.Request, id, orderId int64) {
	a.readItemRemoval(w, r, orderId, &id)
}

func (a Commerce) ProposeMerchantOrderItemRemoval(w http.ResponseWriter, r *http.Request, id, orderId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(orderId) || r.Body == nil ||
		!httpapi.ValidJSONContentType(r) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 8192, "requestId", "expectedRevision", "itemIds", "reason")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	key, kOK := httpapi.ParseCanonicalUUID(f["requestId"])
	rev, rOK := itemRemovalRevision(f["expectedRevision"])
	reason, reasonOK := f["reason"].(string)
	items, iOK := f["itemIds"].([]any)
	if !kOK || !rOK || !reasonOK || !validItemRemovalReason(reason) || !iOK || len(items) < 1 || len(items) > 100 {
		httpapi.WriteError(w, 400)
		return
	}
	ids := make([]int64, 0, len(items))
	for _, item := range items {
		n, valid := httpapi.ParseStrictInt64(item, 1, 9007199254740991)
		if !valid || (len(ids) > 0 && ids[len(ids)-1] >= n) {
			httpapi.WriteError(w, 400)
			return
		}
		ids = append(ids, n)
	}
	raw, err := a.queries.ProposeOrderItemRemoval(r.Context(), queries.ProposeOrderItemRemovalParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, Target: orderId, Expected: rev,
		RequestKey: pgtype.UUID{Bytes: key, Valid: true}, Items: ids, Reason: reason,
	})
	writeItemRemoval(w, raw, err, orderId, false)
}

func (a Commerce) DecideCustomerOrderItemRemoval(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || r.Body == nil || !httpapi.ValidJSONContentType(r) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "expectedRevision", "proposalId", "accept")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	key, kOK := httpapi.ParseCanonicalUUID(f["requestId"])
	proposal, pOK := httpapi.ParseCanonicalUUID(f["proposalId"])
	rev, rOK := itemRemovalRevision(f["expectedRevision"])
	accept, aOK := f["accept"].(bool)
	if !kOK || !pOK || !rOK || !aOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.DecideOrderItemRemoval(r.Context(), queries.DecideOrderItemRemovalParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Proposal: pgtype.UUID{Bytes: proposal, Valid: true},
		Expected: rev, RequestKey: pgtype.UUID{Bytes: key, Valid: true}, Accept: accept,
	})
	writeItemRemoval(w, raw, err, id, false)
}
