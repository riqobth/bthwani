package commerce

import (
	"encoding/json"
	"net/http"
	"strconv"
	"strings"
	"unicode"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	openapi_types "github.com/oapi-codegen/runtime/types"
	"github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validDraftNote(raw string) (string, bool) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return "", true
	}
	if len([]rune(trimmed)) > 300 {
		return "", false
	}
	for _, r := range trimmed {
		if unicode.IsControl(r) {
			return "", false
		}
	}
	return trimmed, true
}

func writeDraftOrderResult[T any](w http.ResponseWriter, raw []byte, err error) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var status int
	if json.Unmarshal(raw, &status) == nil {
		switch status {
		case 400, 403, 404, 409:
			httpapi.WriteError(w, status)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	var payload T
	if json.Unmarshal(raw, &payload) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, payload)
}

func (a Commerce) ListStoreDraftOrders(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ListStoreDraftOrders(r.Context(), queries.ListStoreDraftOrdersParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore: id,
	})
	writeDraftOrderResult[[]httpapi.DraftOrder](w, raw, err)
}

func (a Commerce) CreateStoreDraftOrder(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(r.Body, 8192, []string{"items"}, []string{"note", "ttlHours"})
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	rawItems, okItems := fields["items"].([]any)
	if !okItems || len(rawItems) < 1 || len(rawItems) > 25 {
		httpapi.WriteError(w, 400)
		return
	}
	itemIDs := make([]int64, 0, len(rawItems))
	quantities := make([]int32, 0, len(rawItems))
	seen := make(map[int64]struct{}, len(rawItems))
	for _, entry := range rawItems {
		obj, okObj := entry.(map[string]any)
		if !okObj || len(obj) != 2 {
			httpapi.WriteError(w, 400)
			return
		}
		itemID, okID := httpapi.ParseStrictInt64(obj["itemId"], 1, 9007199254740991)
		qty, okQty := httpapi.ParseStrictInt32(obj["quantity"], 1, 99)
		if !okID || !okQty {
			httpapi.WriteError(w, 400)
			return
		}
		if _, dup := seen[itemID]; dup {
			httpapi.WriteError(w, 400)
			return
		}
		seen[itemID] = struct{}{}
		itemIDs = append(itemIDs, itemID)
		quantities = append(quantities, qty)
	}
	var note pgtype.Text
	if rawNote, exists := fields["note"]; exists {
		s, isStr := rawNote.(string)
		if !isStr {
			httpapi.WriteError(w, 400)
			return
		}
		trimmed, okNote := validDraftNote(s)
		if !okNote {
			httpapi.WriteError(w, 400)
			return
		}
		if trimmed != "" {
			note = pgtype.Text{String: trimmed, Valid: true}
		}
	}
	ttl := int32(24)
	if rawTTL, exists := fields["ttlHours"]; exists {
		parsedTTL, okTTL := httpapi.ParseStrictInt32(rawTTL, 1, 168)
		if !okTTL {
			httpapi.WriteError(w, 400)
			return
		}
		ttl = parsedTTL
	}
	raw, err := a.queries.CreateStoreDraftOrder(r.Context(), queries.CreateStoreDraftOrderParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore: id,
		ItemIds:     itemIDs,
		Quantities:  quantities,
		Note:        note,
		TtlHours:    ttl,
	})
	writeDraftOrderResult[httpapi.DraftOrder](w, raw, err)
}

func (a Commerce) CancelStoreDraftOrder(w http.ResponseWriter, r *http.Request, id int64, draftId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(draftId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 1024, "revision")
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	rawRev, isStr := fields["revision"].(string)
	rev, errRev := strconv.ParseInt(rawRev, 10, 64)
	if !isStr || errRev != nil || rev < 1 || strconv.FormatInt(rev, 10) != rawRev {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CancelStoreDraftOrder(r.Context(), queries.CancelStoreDraftOrderParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore:      id,
		DraftID:          draftId,
		ExpectedRevision: rev,
	})
	writeDraftOrderResult[httpapi.DraftOrder](w, raw, err)
}

func (a Commerce) GetDraftOrderByToken(w http.ResponseWriter, r *http.Request, token openapi_types.UUID) {
	parsed := uuid.UUID(token)
	if parsed == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetDraftOrderByToken(r.Context(), pgtype.UUID{Bytes: parsed, Valid: true})
	writeDraftOrderResult[httpapi.DraftOrder](w, raw, err)
}

func (a Commerce) ConfirmDraftOrder(w http.ResponseWriter, r *http.Request, token openapi_types.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	parsedToken := uuid.UUID(token)
	if parsedToken == uuid.Nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(
		r.Body,
		4096,
		[]string{"requestId"},
		[]string{"handoverMethod", "serviceAreaId", "deliveryAddress", "recipientName", "deliverySource"},
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	reqID, okReq := httpapi.ParseCanonicalUUID(fields["requestId"])
	if !okReq || reqID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	handover := "pickup"
	if rawH, exists := fields["handoverMethod"]; exists {
		s, isStr := rawH.(string)
		if !isStr || (s != "pickup" && s != "delivery") {
			httpapi.WriteError(w, 400)
			return
		}
		handover = s
	}
	params := queries.ConfirmDraftOrderParams{
		Subject:        pgtype.UUID{Bytes: subject, Valid: true},
		Token:          pgtype.UUID{Bytes: parsedToken, Valid: true},
		RequestKey:     pgtype.UUID{Bytes: reqID, Valid: true},
		HandoverMethod: handover,
	}
	if rawArea, exists := fields["serviceAreaId"]; exists {
		areaID, okArea := httpapi.ParseStrictInt64(rawArea, 1, 9007199254740991)
		if !okArea {
			httpapi.WriteError(w, 400)
			return
		}
		params.ServiceAreaID = pgtype.Int8{Int64: areaID, Valid: true}
	}
	if rawAddr, exists := fields["deliveryAddress"]; exists {
		s, isStr := rawAddr.(string)
		if !isStr || !httpapi.ValidTextField(s, 240) {
			httpapi.WriteError(w, 400)
			return
		}
		params.DeliveryAddress = pgtype.Text{String: s, Valid: true}
	}
	if rawRecip, exists := fields["recipientName"]; exists {
		s, isStr := rawRecip.(string)
		if !isStr || !httpapi.ValidTextField(s, 100) {
			httpapi.WriteError(w, 400)
			return
		}
		params.RecipientName = pgtype.Text{String: s, Valid: true}
	}
	if rawSrc, exists := fields["deliverySource"]; exists {
		s, isStr := rawSrc.(string)
		if !isStr || (s != "bthwani" && s != "store") {
			httpapi.WriteError(w, 400)
			return
		}
		params.DeliverySource = pgtype.Text{String: s, Valid: true}
	}
	raw, err := a.queries.ConfirmDraftOrder(r.Context(), params)
	writeDraftOrderResult[httpapi.ConfirmDraftOrderResult](w, raw, err)
}
