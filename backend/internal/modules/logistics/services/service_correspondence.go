package services

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// Service correspondence is scoped by the current request owner or active
// Operator in Logistics. It never grants access to commerce or dispatch data.
// Keep the required page flag nullable while decoding so a missing flag is
// distinguishable from a valid false value.
type serviceMessagePage struct {
	Items []httpapi.ServiceCorrespondenceMessage `json:"items"`
	More  *bool                                  `json:"more"`
}

// Decode only the public projection. Fail closed if a database change adds
// private fields or returns a malformed receipt after a possible write.
func decodeServiceMessageProjection(raw []byte, result any) bool {
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	if dec.Decode(result) != nil {
		return false
	}
	return dec.Decode(new(any)) == io.EOF
}

func validServiceMessage(m httpapi.ServiceCorrespondenceMessage, id int64) bool {
	_, bodyOK := safeText(m.Body, 1000)
	return httpapi.ValidSafeID(m.Id) && m.ServiceRequestId == id && m.Role.Valid() && bodyOK && !m.SentAt.IsZero()
}

func validServiceMessagePage(p serviceMessagePage, id int64, before any) bool {
	if p.Items == nil || p.More == nil || len(p.Items) > 50 || (*p.More && len(p.Items) != 50) {
		return false
	}
	for i, m := range p.Items {
		if !validServiceMessage(m, id) || (i > 0 && p.Items[i-1].Id <= m.Id) {
			return false
		}
		if cursor, ok := before.(int64); ok && m.Id >= cursor {
			return false
		}
	}
	return true
}

func (a *Services) serviceCorrespondenceResult(w http.ResponseWriter, r *http.Request, query string, result any, args ...any) bool {
	var raw []byte
	err := a.db.QueryRow(r.Context(), query, args...).Scan(&raw)
	if err != nil {
		var pgerr *pgconn.PgError
		if errors.As(err, &pgerr) {
			switch pgerr.Code {
			case "42501":
				httpapi.WriteError(w, 403)
				return false
			case "22023", "22P02":
				httpapi.WriteError(w, 400)
				return false
			case "P0409":
				httpapi.WriteError(w, 409)
				return false
			case "P0429":
				httpapi.WriteError(w, 429)
				return false
			}
		}
		httpapi.WriteError(w, 503)
		return false
	}
	if raw == nil || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return false
	}
	if !decodeServiceMessageProjection(raw, result) {
		httpapi.WriteError(w, 503)
		return false
	}
	return true
}

func (a *Services) listServiceCorrespondence(w http.ResponseWriter, r *http.Request, id int64, operator bool) {
	auth := a.customer
	if operator {
		auth = a.operator
	}
	subject, ok := auth(w, r)
	if !ok {
		return
	}
	before, cursorOK := pageBefore(r)
	if !httpapi.ValidSafeID(id) || !cursorOK {
		httpapi.WriteError(w, 400)
		return
	}
	var page serviceMessagePage
	if !a.serviceCorrespondenceResult(w, r, "SELECT logistics.service_correspondence($1::uuid,$2::bigint,$3::boolean,$4::bigint)",
		&page, subjectID(subject), id, operator, before) {
		return
	}
	if !validServiceMessagePage(page, id, before) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, httpapi.ServiceCorrespondencePage{Items: page.Items, More: *page.More})
}

func (a *Services) sendServiceCorrespondence(w http.ResponseWriter, r *http.Request, id int64, operator bool) {
	auth := a.customer
	if operator {
		auth = a.operator
	}
	subject, ok := auth(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := fields(w, r, []string{"requestId", "body"}, nil, nil, 16384)
	if !ok {
		return
	}
	// UUID text is case insensitive. Require the standard hyphenated form
	// and reject the nil UUID before converting to PostgreSQL's UUID type.
	rawID, _ := f["requestId"].(string)
	requestID, idOK := key(strings.ToLower(rawID))
	body, bodyOK := safeText(f["body"], 1000)
	if !idOK || !bodyOK {
		httpapi.WriteError(w, 400)
		return
	}
	var message httpapi.ServiceCorrespondenceMessage
	if !a.serviceCorrespondenceResult(w, r, "SELECT logistics.send_service_correspondence($1::uuid,$2::bigint,$3::boolean,$4::uuid,$5::text)",
		&message, subjectID(subject), id, operator, requestID, body) {
		return
	}
	role := httpapi.ServiceCorrespondenceMessageRoleCustomer
	if operator {
		role = httpapi.ServiceCorrespondenceMessageRoleOperator
	}
	if !validServiceMessage(message, id) || message.Role != role || message.Body != body {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, message)
}

// ListCustomerServiceCorrespondence and its Operator counterpart authorize
// every page against the current request owner and active Operator.
func (a *Services) ListCustomerServiceCorrespondence(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.ListCustomerServiceCorrespondenceParams) {
	a.listServiceCorrespondence(w, r, id, false)
}

func (a *Services) ListOperatorServiceCorrespondence(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.ListOperatorServiceCorrespondenceParams) {
	a.listServiceCorrespondence(w, r, id, true)
}

func (a *Services) SendCustomerServiceCorrespondence(w http.ResponseWriter, r *http.Request, id int64) {
	a.sendServiceCorrespondence(w, r, id, false)
}

func (a *Services) SendOperatorServiceCorrespondence(w http.ResponseWriter, r *http.Request, id int64) {
	a.sendServiceCorrespondence(w, r, id, true)
}
