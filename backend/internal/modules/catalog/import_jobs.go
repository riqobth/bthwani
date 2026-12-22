package catalog

import (
	"encoding/json"
	"net/http"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Catalog) catalogueImport(w http.ResponseWriter, r *http.Request, store int64, action string) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) {
		httpapi.WriteError(w, 400)
		return
	}
	params := queries.CatalogueImportJobParams{Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, Action: action}
	if action != "read" {
		if !httpapi.ValidJSONContentType(r) {
			httpapi.WriteError(w, 400)
			return
		}
		fields := []string{"requestId", "index"}
		if action == "create" {
			fields = []string{"requestId", "commands"}
		}
		body, valid := httpapi.DecodeObjectFields(r.Body, 262144, fields...)
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		key, valid := body["requestId"].(string)
		id, err := uuid.Parse(key)
		if !valid || err != nil || id == uuid.Nil || len(key) != 36 || strings.ToLower(key) != key {
			httpapi.WriteError(w, 400)
			return
		}
		params.RequestKey = pgtype.UUID{Bytes: id, Valid: true}
		if action == "create" {
			commands, valid := body["commands"].([]any)
			if !valid || len(commands) < 1 || len(commands) > 100 {
				httpapi.WriteError(w, 400)
				return
			}
			params.Commands, err = json.Marshal(commands)
			if err != nil {
				httpapi.WriteError(w, 400)
				return
			}
		} else {
			index, valid := httpapi.ParseStrictInt64(body["index"], 0, 100)
			if !valid {
				httpapi.WriteError(w, 400)
				return
			}
			params.Expected = pgtype.Int4{Int32: int32(index), Valid: true}
		}
	}
	data, err := a.queries.CatalogueImportJob(r.Context(), params)
	sharedCatalogueResponse(w, data, err)
}

func (a Catalog) GetStoreCatalogueImport(w http.ResponseWriter, r *http.Request, id int64) {
	a.catalogueImport(w, r, id, "read")
}
func (a Catalog) CreateStoreCatalogueImport(w http.ResponseWriter, r *http.Request, id int64) {
	a.catalogueImport(w, r, id, "create")
}
func (a Catalog) AdvanceStoreCatalogueImport(w http.ResponseWriter, r *http.Request, id int64) {
	a.catalogueImport(w, r, id, "advance")
}
func (a Catalog) CloseStoreCatalogueImport(w http.ResponseWriter, r *http.Request, id int64) {
	a.catalogueImport(w, r, id, "close")
}
