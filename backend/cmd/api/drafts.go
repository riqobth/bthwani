package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"github.com/jackc/pgx/v5"
	"io"
	"mime"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func stringFields(body io.Reader, limit int, names ...string) (map[string]string, bool) {
	fields, ok := allowedStringFields(body, limit, names...)
	return fields, ok && len(fields) == len(names)
}

func allowedStringFields(body io.Reader, limit int, names ...string) (map[string]string, bool) {
	raw, err := io.ReadAll(io.LimitReader(body, int64(limit)+1))
	if err != nil || len(raw) > limit || !utf8.Valid(raw) {
		return nil, false
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	if token, err := dec.Token(); err != nil || token != json.Delim('{') {
		return nil, false
	}
	fields := map[string]string{}
	for dec.More() {
		key, err := dec.Token()
		k, valid := key.(string)
		if err != nil || !valid || !slices.Contains(names, k) {
			return nil, false
		}

		if _, exists := fields[k]; exists {
			return nil, false
		}
		var value *string
		if dec.Decode(&value) != nil || value == nil {
			return nil, false
		}
		fields[k] = *value
	}
	if token, err := dec.Token(); err != nil || token != json.Delim('}') {
		return nil, false
	}
	if _, err := dec.Token(); err != io.EOF {
		return nil, false
	}
	return fields, true
}

func validField(value string, limit int) bool {
	return value == strings.TrimSpace(value) && utf8.RuneCountInString(value) <= limit &&
		strings.IndexFunc(value, unicode.IsControl) < 0 && !strings.ContainsRune(value, utf8.RuneError)
}

func decodeDraft(body io.Reader) (httpapi.StoreDraftInput, bool) {
	var input httpapi.StoreDraftInput
	fields, ok := stringFields(body, 4096, "name", "requestId")
	if !ok {
		return input, false
	}
	id, err := uuid.Parse(fields["requestId"])
	name := fields["name"]
	if err != nil || id == uuid.Nil || len(fields["requestId"]) != 36 || name == "" ||
		!validField(name, 100) {
		return input, false
	}
	return httpapi.StoreDraftInput{Name: name, RequestId: id}, true
}

func (a api) CreateStoreDraft(w http.ResponseWriter, r *http.Request, _ httpapi.CreateStoreDraftParams) {
	subject, ok := a.subject(w, r)
	if !ok {
		return
	}
	media, _, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if err != nil || media != "application/json" || len(r.Header.Values("Content-Type")) != 1 {
		reject(w, 400)
		return
	}
	input, ok := decodeDraft(r.Body)
	if !ok {
		reject(w, 400)
		return
	}
	id, err := a.merchantsQueries.CreateStoreDraft(r.Context(), merchantsqueries.CreateStoreDraftParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		RequestKey:  pgtype.UUID{Bytes: input.RequestId, Valid: true},
		DisplayName: input.Name,
	})
	switch {
	case err != nil:
		reject(w, 503)
	case id == 0:
		reject(w, 403)
	case id < 0:
		reject(w, 409)
	default:
		respond(w, 200, httpapi.Store{Id: id, Name: input.Name})
	}
}

func (a api) GetDraftProfile(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.subject(w, r)
	if !ok {
		return
	}
	if id < 1 || id > 9007199254740991 {
		reject(w, 400)
		return
	}
	if _, linked := a.linkedPerson(w, r, subject); !linked {
		return
	}
	row, err := a.merchantsQueries.OwnerDraft(r.Context(), merchantsqueries.OwnerDraftParams{ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true}, ID: id})
	if errors.Is(err, pgx.ErrNoRows) {
		reject(w, 404)
		return
	}
	if err != nil {
		reject(w, 503)
		return
	}
	respond(w, 200, httpapi.DraftProfile{Name: row.Name, City: row.City, Activity: row.Activity, Address: row.Address, Revision: strconv.FormatInt(row.Revision, 10), Stage: httpapi.DraftProfileStage(row.Stage)})
}

func (a api) SaveDraftProfile(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.SaveDraftProfileParams) {
	subject, ok := a.subject(w, r)
	if !ok {
		return
	}
	media, _, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if id < 1 || id > 9007199254740991 || err != nil || media != "application/json" || len(r.Header.Values("Content-Type")) != 1 {
		reject(w, 400)
		return
	}
	// 500 Unicode code points can take 6000 bytes as escaped surrogate pairs.
	f, ok := stringFields(r.Body, 8192, "name", "city", "activity", "address", "stage", "revision")
	revision, err := strconv.ParseInt(f["revision"], 10, 64)
	if !ok || err != nil || revision < 1 || strconv.FormatInt(revision, 10) != f["revision"] ||
		f["name"] == "" || !validField(f["name"], 100) || !validField(f["city"], 80) || !validField(f["address"], 240) || !validField(f["activity"], 80) ||
		(f["stage"] != "draft" && f["stage"] != "submitted") ||
		(f["stage"] == "submitted" && (f["city"] == "" || f["activity"] == "" || f["address"] == "")) {
		reject(w, 400)
		return
	}
	if _, linked := a.linkedPerson(w, r, subject); !linked {
		return
	}
	next, err := a.merchantsQueries.SaveDraft(r.Context(), merchantsqueries.SaveDraftParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Expected: revision, DisplayName: f["name"],
		City: f["city"], Activity: f["activity"], Address: f["address"], Stage: f["stage"],
	})
	switch {
	case err != nil:
		reject(w, 503)
	case next == 0:
		reject(w, 404)
	case next < 0:
		reject(w, 409)
	default:
		f["revision"] = strconv.FormatInt(next, 10)
		respond(w, 200, f)
	}
}
