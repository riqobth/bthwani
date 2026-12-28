package discovery

import (
	"bytes"
	"encoding/json"
	"net/http"
	"reflect"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const maxListRevision int64 = 9007199254740991

func listRevision(value string) (int64, bool) {
	n, err := strconv.ParseInt(value, 10, 64)
	return n, err == nil && n >= 0 && n <= maxListRevision && strconv.FormatInt(n, 10) == value
}

// Validate the response before exposing it to the client. SQL owns the write rules.
func decodeShoppingLists(raw []byte) (httpapi.ShoppingLists, bool) {
	var out httpapi.ShoppingLists
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	if dec.Decode(&out) != nil || out.Lists == nil || len(out.Lists) > 20 {
		return out, false
	}
	if _, ok := listRevision(out.Revision); !ok {
		return out, false
	}
	ids := make(map[uuid.UUID]bool, len(out.Lists))
	for _, list := range out.Lists {
		id := uuid.UUID(list.Id)
		if id == uuid.Nil || ids[id] || list.Name == "" || !httpapi.ValidTextField(list.Name, 80) ||
			len(list.Items) < 1 || len(list.Items) > 50 {
			return out, false
		}
		ids[id] = true
		items := make(map[[2]int64]bool, len(list.Items))
		stores := make(map[int64]bool)
		for _, item := range list.Items {
			key := [2]int64{item.StoreId, item.ItemId}
			if !httpapi.ValidSafeID(item.StoreId) || !httpapi.ValidSafeID(item.ItemId) ||
				item.Quantity < 1 || item.Quantity > 10000 || items[key] {
				return out, false
			}
			items[key] = true
			stores[item.StoreId] = true
		}
		if len(stores) > 10 {
			return out, false
		}
	}
	return out, true
}

func (d Discovery) GetShoppingLists(w http.ResponseWriter, r *http.Request) {
	subject, ok := d.subject(w, r)
	if !ok {
		return
	}
	raw, err := d.queries.ShoppingLists(r.Context(), queries.ShoppingListsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true},
	})
	respond(w, raw, err, func(raw []byte) bool { _, valid := decodeShoppingLists(raw); return valid })
}

func (d Discovery) SaveShoppingLists(w http.ResponseWriter, r *http.Request) {
	subject, ok := d.subject(w, r)
	if !ok {
		return
	}
	body, ok := httpapi.ReadJSONObject(r, 128<<10)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(bytes.NewReader(body), 128<<10, "revision", "lists")
	input, valid := decodeShoppingLists(body)
	revision, revisionOK := listRevision(input.Revision)
	if !ok || !valid || !revisionOK || revision >= maxListRevision {
		httpapi.WriteError(w, 400)
		return
	}
	// Preserve the original JSON keys for the database's strict validation.
	desired, err := json.Marshal(fields["lists"])
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := d.queries.ShoppingLists(r.Context(), queries.ShoppingListsParams{
		Subject:  pgtype.UUID{Bytes: subject, Valid: true},
		Expected: pgtype.Int8{Int64: revision, Valid: true}, Desired: desired,
	})
	respond(w, raw, err, func(raw []byte) bool {
		saved, ok := decodeShoppingLists(raw)
		return ok && saved.Revision == strconv.FormatInt(revision+1, 10) && reflect.DeepEqual(saved.Lists, input.Lists)
	})
}
