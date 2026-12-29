package merchants

import (
	"errors"
	"net/http"
	"strconv"
	"strings"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// storeSearchMetadata is shared by the public API and initial Customer Web HTML.
func storeSearchMetadata(id int64, name, about string, indexable bool) httpapi.StoreSearchMetadata {
	robots := httpapi.Noindexfollow
	if indexable {
		robots = httpapi.Indexfollow
	}
	description := strings.Join(strings.Fields(about), " ")
	if description == "" {
		description = "تعرّف على " + name + " على بثواني."
	}
	runes := []rune(description)
	if len(runes) > 160 {
		description = strings.TrimSpace(string(runes[:160]))
	}
	return httpapi.StoreSearchMetadata{
		Path:        "/store/" + strconv.FormatInt(id, 10),
		Title:       name + " | بثواني",
		Description: description,
		Robots:      robots, SiteName: "بثواني",
	}
}

func (a Merchants) GetStoreSearchIndexing(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	if _, ok = a.requireLinkedPersonID(w, r, subject); !ok {
		return
	}
	row, err := a.queries.GetStoreSearchIndexing(r.Context(), queries.GetStoreSearchIndexingParams{
		ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id,
	})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, httpapi.StoreSearchIndexing{
		Allowed: row.SearchIndexingEnabled, Revision: strconv.FormatInt(row.SearchIndexingRevision, 10),
	})
}

func (a Merchants) SaveStoreSearchIndexing(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.SaveStoreSearchIndexingParams) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFieldsWithOptional(r.Body, 1024, []string{"allowed", "revision"}, nil)
	allowed, okA := fields["allowed"].(bool)
	raw, okR := fields["revision"].(string)
	revision, err := strconv.ParseInt(raw, 10, 64)
	if !ok || !okA || !okR || err != nil || revision < 1 || strconv.FormatInt(revision, 10) != raw {
		httpapi.WriteError(w, 400)
		return
	}
	if _, ok = a.requireLinkedPersonID(w, r, subject); !ok {
		return
	}
	next, err := a.queries.SetStoreSearchIndexing(r.Context(), queries.SetStoreSearchIndexingParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Expected: revision, Enabled: allowed,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == 0:
		httpapi.WriteError(w, 404)
	case next < 0:
		httpapi.WriteError(w, 409)
	default:
		a.GetStoreSearchIndexing(w, r, id)
	}
}
