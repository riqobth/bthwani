package merchants

import (
	"errors"
	"io"
	"net/http"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeDraft(body io.Reader) (httpapi.StoreDraftInput, bool) {
	var input httpapi.StoreDraftInput
	fields, ok := httpapi.DecodeStringFields(body, 4096, "name", "requestId")
	if !ok {
		return input, false
	}
	id, err := uuid.Parse(fields["requestId"])
	name := fields["name"]
	if err != nil || id == uuid.Nil || len(fields["requestId"]) != 36 || name == "" ||
		!httpapi.ValidTextField(name, 100) {
		return input, false
	}
	return httpapi.StoreDraftInput{Name: name, RequestId: id}, true
}

func (a Merchants) CreateStoreDraft(w http.ResponseWriter, r *http.Request, _ httpapi.CreateStoreDraftParams) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, ok := decodeDraft(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	id, err := a.queries.CreateStoreDraft(r.Context(), merchantsqueries.CreateStoreDraftParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		RequestKey:  pgtype.UUID{Bytes: input.RequestId, Valid: true},
		DisplayName: input.Name,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case id == 0:
		httpapi.WriteError(w, 403)
	case id < 0:
		httpapi.WriteError(w, 409)
	default:
		httpapi.WriteJSON(w, 200, httpapi.Store{Id: id, Name: input.Name})
	}
}

func (a Merchants) GetDraftProfile(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	if _, linked := a.requireLinkedPersonID(w, r, subject); !linked {
		return
	}
	row, err := a.queries.OwnerDraft(r.Context(), merchantsqueries.OwnerDraftParams{ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true}, ID: id})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, httpapi.DraftProfile{Name: row.Name, City: row.City, Activity: row.Activity, Address: row.Address, Revision: strconv.FormatInt(row.Revision, 10), Stage: httpapi.DraftProfileStage(row.Stage)})
}

func (a Merchants) SaveDraftProfile(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.SaveDraftProfileParams) {
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	// 500 Unicode code points can take 6000 bytes as escaped surrogate pairs.
	f, ok := httpapi.DecodeStringFields(r.Body, 8192, "name", "city", "activity", "address", "stage", "revision")
	revision, err := strconv.ParseInt(f["revision"], 10, 64)
	if !ok || err != nil || revision < 1 || strconv.FormatInt(revision, 10) != f["revision"] ||
		f["name"] == "" || !httpapi.ValidTextField(f["name"], 100) || !httpapi.ValidTextField(f["city"], 80) || !httpapi.ValidTextField(f["address"], 240) || !httpapi.ValidTextField(f["activity"], 80) ||
		(f["stage"] != "draft" && f["stage"] != "submitted") ||
		(f["stage"] == "submitted" && (f["city"] == "" || f["activity"] == "" || f["address"] == "")) {
		httpapi.WriteError(w, 400)
		return
	}
	if _, linked := a.requireLinkedPersonID(w, r, subject); !linked {
		return
	}
	next, err := a.queries.SaveDraft(r.Context(), merchantsqueries.SaveDraftParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Expected: revision, DisplayName: f["name"],
		City: f["city"], Activity: f["activity"], Address: f["address"], Stage: f["stage"],
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == 0:
		httpapi.WriteError(w, 404)
	case next < 0:
		httpapi.WriteError(w, 409)
	default:
		f["revision"] = strconv.FormatInt(next, 10)
		httpapi.WriteJSON(w, 200, f)
	}
}
