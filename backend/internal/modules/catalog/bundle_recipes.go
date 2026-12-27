package catalog

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type bundleRecipeComponent struct {
	ItemID   int64 `json:"itemId"`
	Quantity int32 `json:"quantity"`
}
type bundleRecipe struct {
	ID         uuid.UUID               `json:"id"`
	StoreID    int64                   `json:"storeId"`
	RequestID  uuid.UUID               `json:"requestId"`
	Name       string                  `json:"name"`
	Components []bundleRecipeComponent `json:"components"`
}

func validBundleRecipe(v bundleRecipe, store int64) bool {
	if v.ID == uuid.Nil || v.RequestID == uuid.Nil || v.StoreID != store || v.Name == "" ||
		!httpapi.ValidTextField(v.Name, 120) || len(v.Components) < 1 || len(v.Components) > 50 {
		return false
	}
	var last int64
	for _, c := range v.Components {
		if !httpapi.ValidSafeID(c.ItemID) || c.ItemID <= last || c.Quantity < 1 || c.Quantity > 10000 {
			return false
		}
		last = c.ItemID
	}
	return true
}
func writeBundleStatus(w http.ResponseWriter, raw []byte, err error) bool {
	if err != nil {
		httpapi.WriteError(w, 503)
		return false
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return false
	case "404":
		httpapi.WriteError(w, 404)
		return false
	case "409":
		httpapi.WriteError(w, 409)
		return false
	}
	return true
}

func parseBundleRequestID(value any) (uuid.UUID, bool) {
	s, ok := value.(string)
	if !ok {
		return uuid.Nil, false
	}
	id, err := uuid.Parse(s)
	return id, err == nil && id != uuid.Nil && id.String() == s
}

func bundleComponents(body io.Reader) ([]int64, []int32, bool) {
	raw, err := io.ReadAll(io.LimitReader(body, 16385))
	if err != nil || len(raw) > 16384 {
		return nil, nil, false
	}
	d := json.NewDecoder(bytes.NewReader(raw))
	t, err := d.Token()
	if err != nil || t != json.Delim('{') {
		return nil, nil, false
	}
	t, err = d.Token()
	if err != nil || t != "components" {
		return nil, nil, false
	}
	t, err = d.Token()
	if err != nil || t != json.Delim('[') {
		return nil, nil, false
	}
	ids := []int64{}
	units := []int32{}
	seen := map[int64]bool{}
	for d.More() {
		if len(ids) >= 50 {
			return nil, nil, false
		}
		var part json.RawMessage
		if d.Decode(&part) != nil {
			return nil, nil, false
		}
		f, ok := httpapi.DecodeObjectFields(bytes.NewReader(part), 1024, "itemId", "quantity")
		if !ok {
			return nil, nil, false
		}
		id, iok := httpapi.ParseStrictInt64(f["itemId"], 1, 9007199254740991)
		qty, qok := httpapi.ParseStrictInt32(f["quantity"], 1, 10000)
		if !iok || !qok || seen[id] {
			return nil, nil, false
		}
		seen[id] = true
		ids = append(ids, id)
		units = append(units, qty)
	}
	t, err = d.Token()
	if err != nil || t != json.Delim(']') || len(ids) == 0 {
		return nil, nil, false
	}
	t, err = d.Token()
	if err != nil || t != json.Delim('}') {
		return nil, nil, false
	}
	if _, err = d.Token(); err != io.EOF {
		return nil, nil, false
	}
	return ids, units, true
}

func recipeInput(body io.Reader) (uuid.UUID, string, []int64, []int32, bool) {
	raw, err := io.ReadAll(io.LimitReader(body, 20001))
	if err != nil || len(raw) > 20000 {
		return uuid.Nil, "", nil, nil, false
	}
	d := json.NewDecoder(bytes.NewReader(raw))
	t, err := d.Token()
	if err != nil || t != json.Delim('{') {
		return uuid.Nil, "", nil, nil, false
	}
	fields := map[string]json.RawMessage{}
	for d.More() {
		t, err = d.Token()
		key, ok := t.(string)
		if err != nil || !ok || (key != "requestId" && key != "name" && key != "components") || fields[key] != nil {
			return uuid.Nil, "", nil, nil, false
		}
		var value json.RawMessage
		if d.Decode(&value) != nil {
			return uuid.Nil, "", nil, nil, false
		}
		fields[key] = value
	}
	t, err = d.Token()
	if err != nil || t != json.Delim('}') || len(fields) != 3 {
		return uuid.Nil, "", nil, nil, false
	}
	if _, err = d.Token(); err != io.EOF {
		return uuid.Nil, "", nil, nil, false
	}
	var request, name string
	if json.Unmarshal(fields["requestId"], &request) != nil || json.Unmarshal(fields["name"], &name) != nil ||
		name == "" || !httpapi.ValidTextField(name, 120) {
		return uuid.Nil, "", nil, nil, false
	}
	id, ok := parseBundleRequestID(request)
	if !ok {
		return uuid.Nil, "", nil, nil, false
	}
	ids, units, ok := bundleComponents(bytes.NewReader(append(append([]byte(`{"components":`), fields["components"]...), '}')))
	return id, name, ids, units, ok
}
func (a Catalog) SaveStoreBundleRecipe(w http.ResponseWriter, r *http.Request, store int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	request, name, ids, units, ok := recipeInput(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SaveBundleRecipe(r.Context(), queries.SaveBundleRecipeParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, RequestKey: pgtype.UUID{Bytes: request, Valid: true},
		RecipeName: name, Items: ids, Units: units})
	if !writeBundleStatus(w, raw, err) {
		return
	}
	var out bundleRecipe
	if json.Unmarshal(raw, &out) != nil || !validBundleRecipe(out, store) || out.RequestID != request || out.Name != name || len(out.Components) != len(ids) {
		httpapi.WriteError(w, 503)
		return
	}
	expected := map[int64]int32{}
	for i, id := range ids {
		expected[id] = units[i]
	}
	for _, c := range out.Components {
		if expected[c.ItemID] != c.Quantity {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, out)
}
func (a Catalog) ListStoreBundleRecipes(w http.ResponseWriter, r *http.Request, store int64, params httpapi.ListStoreBundleRecipesParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || (params.After != nil && *params.After == uuid.Nil) {
		httpapi.WriteError(w, 400)
		return
	}
	var after pgtype.UUID
	var previous uuid.UUID
	if params.After != nil {
		previous = *params.After
		after = pgtype.UUID{Bytes: previous, Valid: true}
	}
	raw, err := a.queries.ListBundleRecipes(r.Context(), queries.ListBundleRecipesParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, AfterID: after})
	if !writeBundleStatus(w, raw, err) {
		return
	}
	var out []bundleRecipe
	if json.Unmarshal(raw, &out) != nil || out == nil || len(out) > 50 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, v := range out {
		if !validBundleRecipe(v, store) || bytes.Compare(v.ID[:], previous[:]) <= 0 {
			httpapi.WriteError(w, 503)
			return
		}
		previous = v.ID
	}
	httpapi.WriteJSON(w, 200, out)
}
