// Package services owns independent enterprise service requests. It has no
// payment, dispatch, or provider side effects.
package services

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"math"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const maxSafe = int64(9007199254740991)

var codePattern = regexp.MustCompile(`^[a-z][a-z0-9_]{1,47}$`)

type QueryRower interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}

type Authorize func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)

// Services is intentionally independent of parcel transport. Authentication
// is checked at the HTTP boundary and ownership is checked again in SQL.
type Services struct {
	db       QueryRower
	customer Authorize
	operator Authorize
}

func New(db QueryRower, customer, operator Authorize) *Services {
	return &Services{db: db, customer: customer, operator: operator}
}

func safeText(v any, limit int) (string, bool) {
	s, ok := v.(string)
	return s, ok && s != "" && utf8.ValidString(s) && httpapi.ValidTextField(s, limit)
}

func key(v any) (pgtype.UUID, bool) {
	s, ok := v.(string)
	if !ok {
		return pgtype.UUID{}, false
	}
	u, err := uuid.Parse(s)
	if err != nil || u == uuid.Nil || u.String() != s {
		return pgtype.UUID{}, false
	}
	return pgtype.UUID{Bytes: u, Valid: true}, true
}

func coord(v any, bound float64) (float64, bool) {
	n, ok := v.(json.Number)
	if !ok {
		return 0, false
	}
	f, err := n.Float64()
	return f, err == nil && !math.IsNaN(f) && !math.IsInf(f, 0) && f >= -bound && f <= bound
}

func fields(w http.ResponseWriter, r *http.Request, required, optional, nullable []string, limit int) (map[string]any, bool) {
	if r.Body == nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return nil, false
	}
	f, ok := httpapi.DecodeObjectFieldsWithOptionalNullable(r.Body, limit, required, optional, nullable)
	if !ok {
		httpapi.WriteError(w, 400)
	}
	return f, ok
}

func subjectID(id uuid.UUID) pgtype.UUID { return pgtype.UUID{Bytes: id, Valid: true} }

func (a *Services) invoke(w http.ResponseWriter, r *http.Request, subject uuid.UUID, missing int, query string, args ...any) {
	a.invokeWithProjection(w, r, subject, missing, noServiceProjection, query, args...)
}

// invokeWithProjection negotiates request responses before executing a write.
// Policy and other responses use noServiceProjection.
func (a *Services) invokeWithProjection(w http.ResponseWriter, r *http.Request, subject uuid.UUID, missing int, projection serviceProjection, query string, args ...any) {
	legacy := false
	if projection != noServiceProjection {
		var ok bool
		legacy, ok = negotiateServiceProjection(w, r)
		if !ok {
			return
		}
	}
	values := append([]any{subjectID(subject)}, args...)
	var raw []byte
	if err := a.db.QueryRow(r.Context(), query, values...).Scan(&raw); err != nil {
		var pgerr *pgconn.PgError
		if errors.As(err, &pgerr) {
			switch pgerr.Code {
			case "22023", "22P02", "22007", "22008":
				httpapi.WriteError(w, 400)
				return
			case "23505", "40001":
				httpapi.WriteError(w, 409)
				return
			case "P0429":
				httpapi.WriteError(w, 429)
				return
			}
		}
		httpapi.WriteError(w, 503)
		return
	}
	if raw == nil || string(raw) == "null" {
		httpapi.WriteError(w, missing)
		return
	}
	if !json.Valid(raw) {
		httpapi.WriteError(w, 503)
		return
	}
	if legacy {
		var err error
		raw, err = legacyServiceProjection(raw, projection)
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func (a *Services) listPolicies(w http.ResponseWriter, r *http.Request, operator bool) {
	auth := a.customer
	if operator {
		auth = a.operator
	}
	subject, ok := auth(w, r)
	if !ok {
		return
	}
	after, ok := pageAfter(r)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	a.invoke(w, r, subject, 403, "SELECT logistics.list_service_policies($1::uuid,$2::boolean,$3::text)", operator, after)
}
func (a *Services) ListCustomerServicePolicies(w http.ResponseWriter, r *http.Request, _ httpapi.ListCustomerServicePoliciesParams) {
	a.listPolicies(w, r, false)
}
func (a *Services) ListOperatorServicePolicies(w http.ResponseWriter, r *http.Request, _ httpapi.ListOperatorServicePoliciesParams) {
	a.listPolicies(w, r, true)
}

func pageAfter(r *http.Request) (any, bool) {
	q := r.URL.Query()
	if len(q) == 0 {
		return nil, true
	}
	if len(q) != 1 || len(q["after"]) != 1 || !codePattern.MatchString(q.Get("after")) {
		return nil, false
	}
	return q.Get("after"), true
}

func (a *Services) SaveOperatorServicePolicy(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.operator(w, r)
	if !ok {
		return
	}
	f, ok := fields(w, r, []string{"code", "revision", "name", "active", "requiresLocations", "requiredDocumentKinds", "quoteTerms", "cancellationTerms"}, nil, nil, 16384)
	if !ok {
		return
	}
	code, cok := f["code"].(string)
	revision, rok := httpapi.ParseStrictInt64(f["revision"], 0, maxSafe-1)
	name, nok := safeText(f["name"], 120)
	active, aok := f["active"].(bool)
	locations, lok := f["requiresLocations"].(bool)
	rawKinds, kok := f["requiredDocumentKinds"].([]any)
	quote, qok := safeText(f["quoteTerms"], 1000)
	cancel, xok := safeText(f["cancellationTerms"], 1000)
	if !cok || !codePattern.MatchString(code) || !rok || !nok || !aok || !lok || !kok || len(rawKinds) > 8 || !qok || !xok {
		httpapi.WriteError(w, 400)
		return
	}
	kinds := make([]string, 0, len(rawKinds))
	seen := map[string]bool{}
	for _, raw := range rawKinds {
		k, ok := raw.(string)
		if !ok || !codePattern.MatchString(k) || seen[k] {
			httpapi.WriteError(w, 400)
			return
		}
		seen[k] = true
		kinds = append(kinds, k)
	}
	a.invoke(w, r, subject, 403, "SELECT logistics.save_service_policy($1::uuid,$2::text,$3::bigint,$4::text,$5::boolean,$6::boolean,$7::text[],$8::text,$9::text)",
		code, revision, name, active, locations, kinds, quote, cancel)
}

// locations accepts either an absent group or two complete address/pin pairs.
func locations(f map[string]any) ([]any, bool) {
	keys := []string{"pickupAddress", "pickupLatitude", "pickupLongitude", "dropoffAddress", "dropoffLatitude", "dropoffLongitude"}
	empty := true
	for _, k := range keys {
		if f[k] != nil {
			empty = false
		}
	}
	if empty {
		return []any{nil, nil, nil, nil, nil, nil}, true
	}
	p, pOK := safeText(f[keys[0]], 240)
	pl, plOK := coord(f[keys[1]], 90)
	pn, pnOK := coord(f[keys[2]], 180)
	d, dOK := safeText(f[keys[3]], 240)
	dl, dlOK := coord(f[keys[4]], 90)
	dn, dnOK := coord(f[keys[5]], 180)
	return []any{p, pl, pn, d, dl, dn}, pOK && plOK && pnOK && dOK && dlOK && dnOK
}

func (a *Services) CreateCustomerServiceRequest(w http.ResponseWriter, r *http.Request, _ httpapi.CreateCustomerServiceRequestParams) {
	subject, ok := a.customer(w, r)
	if !ok {
		return
	}
	locKeys := []string{"pickupAddress", "pickupLatitude", "pickupLongitude", "dropoffAddress", "dropoffLatitude", "dropoffLongitude"}
	f, ok := fields(w, r, []string{"requestId", "policyCode", "policyRevision", "description"}, locKeys, locKeys, 16384)
	if !ok {
		return
	}
	id, iok := key(f["requestId"])
	code, cok := f["policyCode"].(string)
	rev, rok := httpapi.ParseStrictInt64(f["policyRevision"], 1, maxSafe)
	desc, dok := safeText(f["description"], 1000)
	loc, lok := locations(f)
	if !iok || !cok || !codePattern.MatchString(code) || !rok || !dok || !lok {
		httpapi.WriteError(w, 400)
		return
	}
	args := append([]any{id, code, rev, desc}, loc...)
	a.invokeWithProjection(w, r, subject, 403, singleServiceProjection, "SELECT logistics.create_service_request($1::uuid,$2::uuid,$3::text,$4::bigint,$5::text,$6::text,$7::double precision,$8::double precision,$9::text,$10::double precision,$11::double precision)", args...)
}

func pageBefore(r *http.Request) (any, bool) {
	q := r.URL.Query()
	if len(q) == 0 {
		return nil, true
	}
	if len(q) != 1 || len(q["before"]) != 1 {
		return nil, false
	}
	s := q.Get("before")
	if s == "" || strings.Trim(s, "0123456789") != "" || s[0] == '0' {
		return nil, false
	}
	n, err := strconv.ParseInt(s, 10, 64)
	return n, err == nil && httpapi.ValidSafeID(n)
}

func (a *Services) listRequests(w http.ResponseWriter, r *http.Request, operator bool) {
	auth := a.customer
	if operator {
		auth = a.operator
	}
	subject, ok := auth(w, r)
	if !ok {
		return
	}
	before, ok := pageBefore(r)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	a.invokeWithProjection(w, r, subject, 403, pageServiceProjection, "SELECT logistics.list_service_requests($1::uuid,$2::boolean,$3::bigint)", operator, before)
}
func (a *Services) ListCustomerServiceRequests(w http.ResponseWriter, r *http.Request, _ httpapi.ListCustomerServiceRequestsParams) {
	a.listRequests(w, r, false)
}
func (a *Services) ListOperatorServiceRequests(w http.ResponseWriter, r *http.Request, _ httpapi.ListOperatorServiceRequestsParams) {
	a.listRequests(w, r, true)
}

func (a *Services) getRequest(w http.ResponseWriter, r *http.Request, id int64, operator bool) {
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
	a.invokeWithProjection(w, r, subject, 404, singleServiceProjection, "SELECT logistics.service_request_for_actor($1::uuid,$2::bigint,$3::boolean)", id, operator)
}
func (a *Services) GetCustomerServiceRequest(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.GetCustomerServiceRequestParams) {
	a.getRequest(w, r, id, false)
}

// GetCustomerServiceRequestByRequestId recovers the result of an uncertain
// creation using the same key and the authenticated customer's identity.
func (a *Services) GetCustomerServiceRequestByRequestId(w http.ResponseWriter, r *http.Request, requestID uuid.UUID, _ httpapi.GetCustomerServiceRequestByRequestIdParams) {
	subject, ok := a.customer(w, r)
	if !ok {
		return
	}
	if requestID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	a.invokeWithProjection(w, r, subject, 404, singleServiceProjection, "SELECT logistics.service_request_for_customer_key($1::uuid,$2::uuid)", subjectID(requestID))
}
func (a *Services) GetOperatorServiceRequest(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.GetOperatorServiceRequestParams) {
	a.getRequest(w, r, id, true)
}

func validPDF(data []byte) bool {
	return len(data) >= 12 && len(data) <= 1048576 && strings.HasPrefix(string(data[:5]), "%PDF-") &&
		strings.Contains(string(data[max(0, len(data)-1024):]), "%%EOF")
}

func (a *Services) UploadCustomerServiceDocument(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.UploadCustomerServiceDocumentParams) {
	subject, ok := a.customer(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := fields(w, r, []string{"revision", "requestId", "kind", "base64"}, nil, nil, 1400000)
	if !ok {
		return
	}
	rev, rok := httpapi.ParseStrictInt64(f["revision"], 1, maxSafe-1)
	upload, iok := key(f["requestId"])
	kind, kok := f["kind"].(string)
	encoded, eok := f["base64"].(string)
	content, err := base64.StdEncoding.Strict().DecodeString(encoded)
	if !rok || !iok || !kok || !codePattern.MatchString(kind) || !eok || err != nil || !validPDF(content) {
		httpapi.WriteError(w, 400)
		return
	}
	a.invokeWithProjection(w, r, subject, 404, singleServiceProjection, "SELECT logistics.upload_service_document($1::uuid,$2::bigint,$3::bigint,$4::uuid,$5::text,$6::bytea)",
		id, rev, upload, kind, content)
}

func (a *Services) QuoteOperatorServiceRequest(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.QuoteOperatorServiceRequestParams) {
	subject, ok := a.operator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := fields(w, r, []string{"revision", "requestId", "amountMinor", "currency", "scope", "expiresAt"}, nil, nil, 16384)
	if !ok {
		return
	}
	rev, rok := httpapi.ParseStrictInt64(f["revision"], 1, maxSafe-1)
	quote, qok := key(f["requestId"])
	amount, aok := httpapi.ParseStrictInt64(f["amountMinor"], 0, maxSafe)
	currency, cok := f["currency"].(string)
	scope, sok := safeText(f["scope"], 1000)
	expiry, eok := f["expiresAt"].(string)
	expires, err := time.Parse(time.RFC3339, expiry)
	if !rok || !qok || !aok || !cok || !httpapi.ValidCurrencyCodeSyntax(currency) || !sok || !eok || err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	a.invokeWithProjection(w, r, subject, 404, singleServiceProjection, "SELECT logistics.quote_service_request($1::uuid,$2::bigint,$3::bigint,$4::uuid,$5::bigint,$6::text,$7::text,$8::timestamptz)",
		id, rev, quote, amount, currency, scope, expires)
}

func (a *Services) customerTransition(w http.ResponseWriter, r *http.Request, id int64, query string) {
	subject, ok := a.customer(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := fields(w, r, []string{"revision"}, nil, nil, 1024)
	if !ok {
		return
	}
	rev, ok := httpapi.ParseStrictInt64(f["revision"], 1, maxSafe-1)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	a.invokeWithProjection(w, r, subject, 404, singleServiceProjection, query, id, rev)
}
func (a *Services) AcceptCustomerServiceQuote(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.AcceptCustomerServiceQuoteParams) {
	a.customerTransition(w, r, id, "SELECT logistics.accept_service_quote($1::uuid,$2::bigint,$3::bigint)")
}
func (a *Services) CancelCustomerServiceRequest(w http.ResponseWriter, r *http.Request, id int64, _ httpapi.CancelCustomerServiceRequestParams) {
	a.customerTransition(w, r, id, "SELECT logistics.cancel_service_request($1::uuid,$2::bigint,$3::bigint)")
}

func (a *Services) readDocument(w http.ResponseWriter, r *http.Request, id, documentID int64, operator bool) {
	auth := a.customer
	if operator {
		auth = a.operator
	}
	subject, ok := auth(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(documentID) {
		httpapi.WriteError(w, 400)
		return
	}
	var content []byte
	err := a.db.QueryRow(r.Context(), "SELECT logistics.read_service_document($1::uuid,$2::bigint,$3::bigint,$4::boolean)", subjectID(subject), id, documentID, operator).Scan(&content)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && content == nil) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil || !validPDF(content) {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Content-Type", "application/pdf")
	w.Header().Set("Content-Disposition", `attachment; filename="service-document.pdf"`)
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.WriteHeader(200)
	_, _ = w.Write(content)
}
func (a *Services) ReadCustomerServiceDocument(w http.ResponseWriter, r *http.Request, id, documentID int64) {
	a.readDocument(w, r, id, documentID, false)
}
func (a *Services) ReadOperatorServiceDocument(w http.ResponseWriter, r *http.Request, id, documentID int64) {
	a.readDocument(w, r, id, documentID, true)
}
