package notifications

import (
	"bytes"
	"cmp"
	"encoding/json"
	"io"
	"net/http"
	"slices"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/notifications/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type basketReminderItem struct {
	StoreID  int64 `json:"storeId"`
	ItemID   int64 `json:"itemId"`
	Quantity int64 `json:"quantity"`
}

func compareBasketItems(a, b basketReminderItem) int {
	if n := cmp.Compare(a.StoreID, b.StoreID); n != 0 {
		return n
	}
	return cmp.Compare(a.ItemID, b.ItemID)
}

// Reject duplicate keys at every depth before decoding the bounded request.
// The normal JSON decoder otherwise silently keeps the last duplicate.
func uniqueBasketJSON(raw []byte) bool {
	d := json.NewDecoder(bytes.NewReader(raw))
	d.UseNumber()
	var value func(int) bool
	value = func(depth int) bool {
		if depth > 5 {
			return false
		}
		t, err := d.Token()
		if err != nil {
			return false
		}
		delim, ok := t.(json.Delim)
		if !ok {
			return true
		}
		switch delim {
		case '{':
			seen := map[string]bool{}
			for d.More() {
				key, err := d.Token()
				s, ok := key.(string)
				if err != nil || !ok || seen[s] {
					return false
				}
				seen[s] = true
				if !value(depth + 1) {
					return false
				}
			}
		case '[':
			for d.More() {
				if !value(depth + 1) {
					return false
				}
			}
		default:
			return false
		}
		end, err := d.Token()
		return err == nil && ((delim == '{' && end == json.Delim('}')) || (delim == '[' && end == json.Delim(']')))
	}
	if !value(0) {
		return false
	}
	_, err := d.Token()
	return err == io.EOF
}

func parseBasketItems(value any) ([]basketReminderItem, bool) {
	lines, ok := value.([]any)
	if !ok || len(lines) < 1 || len(lines) > 400 {
		return nil, false
	}
	items := make([]basketReminderItem, 0, len(lines))
	counts := map[int64]int{}
	for _, line := range lines {
		m, ok := line.(map[string]any)
		if !ok || len(m) != 3 {
			return nil, false
		}
		store, sOK := httpapi.ParseStrictInt64(m["storeId"], 1, 9007199254740991)
		item, iOK := httpapi.ParseStrictInt64(m["itemId"], 1, 9007199254740991)
		qty, qOK := httpapi.ParseStrictInt64(m["quantity"], 1, 10000)
		if !sOK || !iOK || !qOK {
			return nil, false
		}
		counts[store]++
		if len(counts) > 10 || counts[store] > 50 {
			return nil, false
		}
		items = append(items, basketReminderItem{store, item, qty})
	}
	slices.SortFunc(items, compareBasketItems)
	for i := 1; i < len(items); i++ {
		if compareBasketItems(items[i-1], items[i]) == 0 {
			return nil, false
		}
	}
	return items, true
}

func basketRequest(r *http.Request, consent bool) (uuid.UUID, []basketReminderItem, bool) {
	if !httpapi.ValidJSONContentType(r) {
		return uuid.Nil, nil, false
	}
	raw, err := io.ReadAll(io.LimitReader(r.Body, 65537))
	if err != nil || len(raw) > 65536 || !uniqueBasketJSON(raw) {
		return uuid.Nil, nil, false
	}
	names := []string{"items"}
	if consent {
		names = append(names, "requestId", "consent")
	}
	fields, ok := httpapi.DecodeObjectFields(bytes.NewReader(raw), 65536, names...)
	if !ok {
		return uuid.Nil, nil, false
	}
	var key uuid.UUID
	if consent {
		s, sOK := fields["requestId"].(string)
		var valid bool
		key, valid = httpapi.ParseCanonicalUUID(s)
		if !sOK || !valid || fields["consent"] != true {
			return uuid.Nil, nil, false
		}
	}
	items, ok := parseBasketItems(fields["items"])
	return key, items, ok
}

type basketReminderResult struct {
	ID          int64                `json:"id"`
	RequestID   string               `json:"requestId"`
	Items       []basketReminderItem `json:"items"`
	State       string               `json:"state"`
	CreatedAt   time.Time            `json:"createdAt"`
	DueAt       time.Time            `json:"dueAt"`
	DeliveredAt *time.Time           `json:"deliveredAt"`
	Read        *bool                `json:"read"`
}

func validBasketReminder(r basketReminderResult) bool {
	_, keyOK := httpapi.ParseCanonicalUUID(r.RequestID)
	if !httpapi.ValidSafeID(r.ID) || !keyOK || r.Read == nil || r.CreatedAt.IsZero() ||
		!r.DueAt.After(r.CreatedAt) || len(r.Items) < 1 || len(r.Items) > 400 {
		return false
	}
	counts := map[int64]int{}
	for i, item := range r.Items {
		if !httpapi.ValidSafeID(item.StoreID) || !httpapi.ValidSafeID(item.ItemID) || item.Quantity < 1 || item.Quantity > 10000 ||
			(i > 0 && compareBasketItems(r.Items[i-1], item) >= 0) {
			return false
		}
		counts[item.StoreID]++
		if len(counts) > 10 || counts[item.StoreID] > 50 {
			return false
		}
	}
	switch r.State {
	case "delivered":
		return r.DeliveredAt != nil && !r.DeliveredAt.Before(r.DueAt)
	case "pending", "cancelled", "unavailable":
		return r.DeliveredAt == nil && !*r.Read
	default:
		return false
	}
}

func decodeBasketReminder(raw []byte) (basketReminderResult, bool) {
	var result basketReminderResult
	if !uniqueBasketJSON(raw) {
		return result, false
	}
	d := json.NewDecoder(bytes.NewReader(raw))
	d.DisallowUnknownFields()
	if d.Decode(&result) != nil || !validBasketReminder(result) {
		return result, false
	}
	// Require explicit nullable deliveredAt, even for pending reminders.
	var fields map[string]json.RawMessage
	if json.Unmarshal(raw, &fields) != nil || fields["deliveredAt"] == nil {
		return result, false
	}
	return result, true
}

func writeBasketReminder(w http.ResponseWriter, raw []byte, err error, valid func(basketReminderResult) bool) {
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		result, ok := decodeBasketReminder(raw)
		return ok && (valid == nil || valid(result))
	})
}

func basketSubject(subject uuid.UUID) pgtype.UUID { return pgtype.UUID{Bytes: subject, Valid: true} }

func (a *Notifications) GetBasketReminder(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.PendingBasketReminder(r.Context(), basketSubject(subject))
	if err == nil && string(raw) == "null" {
		w.Header().Set("Cache-Control", "no-store")
		httpapi.WriteJSON(w, 200, json.RawMessage(raw))
		return
	}
	writeBasketReminder(w, raw, err, func(result basketReminderResult) bool { return result.State == "pending" })
}

func (a *Notifications) SetBasketReminder(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	key, items, ok := basketRequest(r, true)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := json.Marshal(items)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	raw, err := a.queries.SetBasketReminder(r.Context(), queries.SetBasketReminderParams{
		Subject: basketSubject(subject), RequestKey: basketSubject(key), Consent: true, Items: data,
	})
	writeBasketReminder(w, raw, err, func(result basketReminderResult) bool {
		return result.RequestID == key.String() && slices.Equal(result.Items, items)
	})
}

func (a *Notifications) CancelBasketReminder(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CancelBasketReminder(r.Context(), queries.CancelBasketReminderParams{Subject: basketSubject(subject), Target: id})
	writeBasketReminder(w, raw, err, func(result basketReminderResult) bool { return result.ID == id && result.State != "pending" })
}

func (a *Notifications) ReconcileBasketReminder(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	_, items, ok := basketRequest(r, false)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := json.Marshal(items)
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	raw, err := a.queries.ReconcileBasketReminder(r.Context(), queries.ReconcileBasketReminderParams{Subject: basketSubject(subject), Target: id, Items: data})
	writeBasketReminder(w, raw, err, func(result basketReminderResult) bool { return result.ID == id && slices.Equal(result.Items, items) })
}

func (a *Notifications) ReadBasketReminder(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadBasketReminder(r.Context(), queries.ReadBasketReminderParams{Subject: basketSubject(subject), Target: id})
	writeBasketReminder(w, raw, err, func(result basketReminderResult) bool {
		return result.ID == id && result.State == "delivered" && *result.Read
	})
}

func (a *Notifications) ListBasketReminderHistory(w http.ResponseWriter, r *http.Request, p httpapi.ListBasketReminderHistoryParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if len(r.URL.Query()["before"]) > 1 || (p.Before != nil && !httpapi.ValidSafeID(*p.Before)) {
		httpapi.WriteError(w, 400)
		return
	}
	var before pgtype.Int8
	if p.Before != nil {
		before = pgtype.Int8{Int64: *p.Before, Valid: true}
	}
	raw, err := a.queries.BasketReminderHistory(r.Context(), queries.BasketReminderHistoryParams{Subject: basketSubject(subject), BeforeID: before})
	writeNotificationResult(w, raw, err, func(raw []byte) bool {
		var page struct {
			Items []json.RawMessage `json:"items"`
			More  *bool             `json:"more"`
		}
		if !uniqueBasketJSON(raw) || json.Unmarshal(raw, &page) != nil || page.Items == nil || page.More == nil ||
			len(page.Items) > 20 || (*page.More && len(page.Items) != 20) {
			return false
		}
		var last int64
		for i, item := range page.Items {
			result, ok := decodeBasketReminder(item)
			if !ok || result.State != "delivered" || (i > 0 && result.ID >= last) || (p.Before != nil && result.ID >= *p.Before) {
				return false
			}
			last = result.ID
		}
		return true
	})
}
