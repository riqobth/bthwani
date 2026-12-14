package main

import (
	"bytes"
	"encoding/json"
	"io"
	"mime"
	"net/http"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeDraft(body io.Reader) (httpapi.StoreDraftInput, bool) {
	var input httpapi.StoreDraftInput
	raw, err := io.ReadAll(io.LimitReader(body, 4097))
	if err != nil || len(raw) > 4096 || !utf8.Valid(raw) {
		return input, false
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	if token, err := dec.Token(); err != nil || token != json.Delim('{') {
		return input, false
	}
	fields := map[string]string{}
	for dec.More() {
		key, err := dec.Token()
		if err != nil || (key != "name" && key != "requestId") {
			return input, false
		}
		k := key.(string)
		if _, exists := fields[k]; exists {
			return input, false
		}
		var value string
		if dec.Decode(&value) != nil {
			return input, false
		}
		fields[k] = value
	}
	if token, err := dec.Token(); err != nil || token != json.Delim('}') {
		return input, false
	}
	if _, err := dec.Token(); err != io.EOF {
		return input, false
	}
	id, err := uuid.Parse(fields["requestId"])
	name := fields["name"]
	if err != nil || id == uuid.Nil || len(fields["requestId"]) != 36 || name == "" ||
		name != strings.TrimSpace(name) || utf8.RuneCountInString(name) > 100 ||
		strings.IndexFunc(name, unicode.IsControl) >= 0 || strings.ContainsRune(name, utf8.RuneError) {
		return input, false
	}
	return httpapi.StoreDraftInput{Name: name, RequestId: id}, true
}

func (a api) CreateStoreDraft(w http.ResponseWriter, r *http.Request) {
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
	id, err := a.q.CreateStoreDraft(r.Context(), queries.CreateStoreDraftParams{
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
