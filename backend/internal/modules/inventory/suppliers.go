package inventory

import (
	"encoding/json"
	"net/http"
	"strconv"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/inventory/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Inventory) ListStoreSuppliers(w http.ResponseWriter, r *http.Request, store int64, params httpapi.ListStoreSuppliersParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) {
		httpapi.WriteError(w, 400)
		return
	}
	var after pgtype.UUID
	if params.After != nil {
		if *params.After == uuid.Nil {
			httpapi.WriteError(w, 400)
			return
		}
		after = pgtype.UUID{Bytes: *params.After, Valid: true}
	}
	raw, err := a.queries.SupplierPage(r.Context(), queries.SupplierPageParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, AfterID: after})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out []httpapi.Supplier
	if json.Unmarshal(raw, &out) != nil || out == nil || len(out) > 100 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, s := range out {
		if s.StoreId != store {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Inventory) CreateStoreSupplier(w http.ResponseWriter, r *http.Request, store int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "name")
	request, rok := httpapi.ParseCanonicalUUID(f["requestId"])
	name, nok := f["name"].(string)
	if !ok || !rok || !nok || name == "" || !httpapi.ValidTextField(name, 120) || strings.TrimSpace(name) != name {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CreateSupplier(r.Context(), queries.CreateSupplierParams{Subject: pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore: store, RequestKey: pgtype.UUID{Bytes: request, Valid: true}, Name: name})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.Supplier
	if json.Unmarshal(raw, &out) != nil || out.StoreId != store || out.RequestId != request || out.Name != name || out.Id == uuid.Nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Inventory) SetStoreSupplierActive(w http.ResponseWriter, r *http.Request, store int64, supplier uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || supplier == uuid.Nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 1024, "revision", "active")
	revText, rok := f["revision"].(string)
	rev, err := strconv.ParseInt(revText, 10, 64)
	active, aok := f["active"].(bool)
	if !ok || !rok || err != nil || rev < 1 || strconv.FormatInt(rev, 10) != revText || !aok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SetSupplierActive(r.Context(), queries.SetSupplierActiveParams{Subject: pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore: store, Supplier: pgtype.UUID{Bytes: supplier, Valid: true}, Expected: rev, Enabled: active})
	if !purchaseStatus(w, raw, err) {
		return
	}
	var out httpapi.Supplier
	if json.Unmarshal(raw, &out) != nil || out.StoreId != store || out.Id != supplier || out.Active != active {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
