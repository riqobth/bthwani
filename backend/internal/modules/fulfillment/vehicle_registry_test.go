package fulfillment

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"github.com/riqobth/bthwani/backend/internal/transport/transporttest"
)

const registryRequestID = "11111111-1111-4111-8111-111111111111"
const registryRegisterBody = `{"requestId":"11111111-1111-4111-8111-111111111111","vehicleType":"car","plateNumber":"ABC-12","makeModel":"Example","color":"Blue"}`
const registryUpdateBody = `{"requestId":"11111111-1111-4111-8111-111111111111","revision":1,"vehicleType":"car","plateNumber":"ABC-12","makeModel":"Example","color":"Blue"}`
const registrySelectBody = `{"requestId":"11111111-1111-4111-8111-111111111111","vehicleId":7,"selectionRevision":0}`
const registryReviewBody = `{"requestId":"11111111-1111-4111-8111-111111111111","revision":1,"decision":"verified","note":"","identityNamespace":"authority","identityReference":"ABC123"}`
const registryDuplicateBody = `{"requestId":"11111111-1111-4111-8111-111111111111","revision":1,"decision":"duplicate","note":"Already registered","identityNamespace":"authority","identityReference":"ABC123","canonicalVehicleId":19}`

// Exercise the real generated queries and HTTP adapter without a database.
type registryTestDB struct {
	pgx.Tx
	t     *testing.T
	query string
	args  []any
	raw   string
	err   error
	calls int
}

func (d *registryTestDB) QueryRow(_ context.Context, query string, args ...any) pgx.Row {
	d.t.Helper()
	d.calls++
	d.query = query
	d.args = args
	return d
}

func (d *registryTestDB) Scan(dest ...any) error {
	if d.err != nil {
		return d.err
	}
	*dest[0].(*[]byte) = []byte(d.raw)
	return nil
}

func registryFixture() map[string]any {
	return map[string]any{
		"id": 7, "captainPersonId": 3, "revision": 1, "identityRevision": 1,
		"vehicleType": "car", "plateNumber": "ABC-12", "makeModel": "Example", "color": "Blue",
		"verificationState": "pending", "reviewNote": nil, "canonicalVehicleId": nil,
		"createdAt": "2026-12-24T09:00:00Z", "updatedAt": "2026-12-24T09:00:00Z",
	}
}

func registryJSON(t *testing.T, v any) string {
	t.Helper()
	raw, err := json.Marshal(v)
	if err != nil {
		t.Fatal(err)
	}
	return string(raw)
}

func registryHandler(db *registryTestDB) Fulfillment {
	return Fulfillment{queries: queries.New(db), linkedSubject: transporttest.LinkedSubject, requireOperator: transporttest.LinkedSubject}
}

func registryHTTP(t *testing.T, handler func(http.ResponseWriter, *http.Request), body string, want int) *httptest.ResponseRecorder {
	t.Helper()
	w := httptest.NewRecorder()
	handler(w, httptest.NewRequest(http.MethodPost, "/", strings.NewReader(body)))
	if w.Code != want {
		t.Fatalf("HTTP %d, want %d, response %s", w.Code, want, w.Body.String())
	}
	return w
}

func TestVehicleRegistryAuthorizationAndRequestSyntax(t *testing.T) {
	deny := func(status int) func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, status)
			return uuid.Nil, false
		}
	}
	f := Fulfillment{linkedSubject: deny(401), requireOperator: deny(403)}
	for _, tc := range []struct {
		name   string
		call   func(http.ResponseWriter, *http.Request)
		status int
	}{
		{"captain list", func(w http.ResponseWriter, r *http.Request) {
			f.ListCaptainVehicleRegistry(w, r, httpapi.ListCaptainVehicleRegistryParams{})
		}, 401},
		{"captain register", f.RegisterCaptainVehicle, 401},
		{"captain update", func(w http.ResponseWriter, r *http.Request) { f.UpdateCaptainRegisteredVehicle(w, r, 7) }, 401},
		{"captain selection", f.SelectCaptainRegisteredVehicle, 401},
		{"operator list", func(w http.ResponseWriter, r *http.Request) {
			f.ListOperatorVehicleRegistry(w, r, httpapi.ListOperatorVehicleRegistryParams{})
		}, 403},
		{"operator authorities", f.ListVehicleIdentityAuthorities, 403},
		{"operator review", func(w http.ResponseWriter, r *http.Request) { f.ReviewRegisteredVehicle(w, r, 7) }, 403},
	} {
		t.Run(tc.name, func(t *testing.T) { registryHTTP(t, tc.call, "not json", tc.status) })
	}

	db := &registryTestDB{t: t}
	f = registryHandler(db)
	for _, tc := range []struct {
		name, body string
		call       func(http.ResponseWriter, *http.Request)
	}{
		{"register missing", `{"requestId":"11111111-1111-4111-8111-111111111111"}`, f.RegisterCaptainVehicle},
		{"register duplicate key", strings.Replace(registryRegisterBody, `"color":"Blue"`, `"color":"Blue","color":"Red"`, 1), f.RegisterCaptainVehicle},
		{"register extra key", strings.Replace(registryRegisterBody, `"color":"Blue"`, `"color":"Blue","captainPersonId":99`, 1), f.RegisterCaptainVehicle},
		{"register null", strings.Replace(registryRegisterBody, `"color":"Blue"`, `"color":null`, 1), f.RegisterCaptainVehicle},
		{"register nil request", strings.Replace(registryRegisterBody, registryRequestID, "00000000-0000-0000-0000-000000000000", 1), f.RegisterCaptainVehicle},
		{"register bad UUID", strings.Replace(registryRegisterBody, registryRequestID, "ABCDEF00-0000-4000-8000-000000000001", 1), f.RegisterCaptainVehicle},
		{"register bad type", strings.Replace(registryRegisterBody, `"car"`, `"truck"`, 1), f.RegisterCaptainVehicle},
		{"register padded text", strings.Replace(registryRegisterBody, `"Blue"`, `" Blue"`, 1), f.RegisterCaptainVehicle},
		{"register control text", strings.Replace(registryRegisterBody, `"Blue"`, `"Blue\n"`, 1), f.RegisterCaptainVehicle},
		{"register oversized", registryRegisterBody + strings.Repeat(" ", 8192), f.RegisterCaptainVehicle},
		{"register trailing", registryRegisterBody + `{}`, f.RegisterCaptainVehicle},
		{"update zero revision", strings.Replace(registryUpdateBody, `"revision":1`, `"revision":0`, 1), func(w http.ResponseWriter, r *http.Request) { f.UpdateCaptainRegisteredVehicle(w, r, 7) }},
		{"update unsafe revision", strings.Replace(registryUpdateBody, `"revision":1`, `"revision":9007199254740991`, 1), func(w http.ResponseWriter, r *http.Request) { f.UpdateCaptainRegisteredVehicle(w, r, 7) }},
		{"update fractional revision", strings.Replace(registryUpdateBody, `"revision":1`, `"revision":1.0`, 1), func(w http.ResponseWriter, r *http.Request) { f.UpdateCaptainRegisteredVehicle(w, r, 7) }},
		{"update invalid path", registryUpdateBody, func(w http.ResponseWriter, r *http.Request) { f.UpdateCaptainRegisteredVehicle(w, r, 0) }},
		{"selection unsafe id", strings.Replace(registrySelectBody, `"vehicleId":7`, `"vehicleId":9007199254740992`, 1), f.SelectCaptainRegisteredVehicle},
		{"selection negative revision", strings.Replace(registrySelectBody, `"selectionRevision":0`, `"selectionRevision":-1`, 1), f.SelectCaptainRegisteredVehicle},
		{"selection null revision", strings.Replace(registrySelectBody, `"selectionRevision":0`, `"selectionRevision":null`, 1), f.SelectCaptainRegisteredVehicle},
		{"review missing reference", strings.Replace(registryReviewBody, `,"identityReference":"ABC123"`, "", 1), func(w http.ResponseWriter, r *http.Request) { f.ReviewRegisteredVehicle(w, r, 7) }},
		{"review invalid namespace", strings.Replace(registryReviewBody, `"authority"`, `"Authority"`, 1), func(w http.ResponseWriter, r *http.Request) { f.ReviewRegisteredVehicle(w, r, 7) }},
		{"review invalid reference", strings.Replace(registryReviewBody, `"ABC123"`, `"abc-123"`, 1), func(w http.ResponseWriter, r *http.Request) { f.ReviewRegisteredVehicle(w, r, 7) }},
		{"review null optional", strings.Replace(registryReviewBody, `"identityReference":"ABC123"`, `"identityReference":null`, 1), func(w http.ResponseWriter, r *http.Request) { f.ReviewRegisteredVehicle(w, r, 7) }},
		{"review duplicate self", strings.Replace(registryDuplicateBody, `"canonicalVehicleId":19`, `"canonicalVehicleId":7`, 1), func(w http.ResponseWriter, r *http.Request) { f.ReviewRegisteredVehicle(w, r, 7) }},
		{"review duplicate without note", strings.Replace(registryDuplicateBody, `"Already registered"`, `""`, 1), func(w http.ResponseWriter, r *http.Request) { f.ReviewRegisteredVehicle(w, r, 7) }},
		{"review rejected with evidence", strings.Replace(registryReviewBody, `"verified"`, `"rejected"`, 1), func(w http.ResponseWriter, r *http.Request) { f.ReviewRegisteredVehicle(w, r, 7) }},
	} {
		t.Run(tc.name, func(t *testing.T) { registryHTTP(t, tc.call, tc.body, 400) })
	}
	if db.calls != 0 {
		t.Fatalf("invalid requests made %d database calls", db.calls)
	}
}

func TestVehicleRegistryCursorAndPageScope(t *testing.T) {
	db := &registryTestDB{t: t}
	f := registryHandler(db)
	for _, before := range []int64{0, -1, 9007199254740992} {
		w := httptest.NewRecorder()
		f.ListCaptainVehicleRegistry(w, httptest.NewRequest(http.MethodGet, "/", nil), httpapi.ListCaptainVehicleRegistryParams{Before: &before})
		if w.Code != 400 {
			t.Fatalf("captain cursor %d: %d", before, w.Code)
		}
		w = httptest.NewRecorder()
		f.ListOperatorVehicleRegistry(w, httptest.NewRequest(http.MethodGet, "/", nil), httpapi.ListOperatorVehicleRegistryParams{Before: &before})
		if w.Code != 400 {
			t.Fatalf("operator cursor %d: %d", before, w.Code)
		}
	}
	if db.calls != 0 {
		t.Fatal("invalid cursor reached storage")
	}
	before := int64(8)
	first, second := registryFixture(), registryFixture()
	second["id"] = 6
	selection := map[string]any{"vehicleId": nil, "revision": 0}
	page := func(items ...map[string]any) string {
		return registryJSON(t, map[string]any{"items": items, "more": false, "selection": selection})
	}
	db.raw = page(first, second)
	w := httptest.NewRecorder()
	f.ListCaptainVehicleRegistry(w, httptest.NewRequest(http.MethodGet, "/", nil), httpapi.ListCaptainVehicleRegistryParams{Before: &before})
	if w.Code != 200 || !strings.HasPrefix(db.query, "-- name: ListRegisteredVehicles :one") ||
		db.args[0] != (pgtype.UUID{Bytes: uuid.MustParse("88881000-0000-4000-8000-000000000001"), Valid: true}) ||
		db.args[1] != (pgtype.Int8{Int64: 8, Valid: true}) {
		t.Fatalf("scoped list query or response incorrect: %d %v %s", w.Code, db.args, w.Body)
	}
	for _, tc := range []struct{ name, raw string }{
		{"cursor not exclusive", page(first, second)}, // tested below with a tighter cursor
		{"out of order", page(second, first)},
		{"duplicate ID", page(first, first)},
		{"mixed captains", func() string { second["captainPersonId"] = 4; return page(first, second) }()},
		{"missing nullable selection", registryJSON(t, map[string]any{"items": []any{}, "more": false, "selection": map[string]any{"revision": 0}})},
		{"invalid selected ID", registryJSON(t, map[string]any{"items": []any{}, "more": false, "selection": map[string]any{"vehicleId": 0, "revision": 1}})},
		{"invalid more", registryJSON(t, map[string]any{"items": []any{}, "more": true, "selection": selection})},
		{"private fields", strings.Replace(page(first), `"color":"Blue"`, `"color":"Blue","identityReference":"SECRET"`, 1)},
	} {
		t.Run(tc.name, func(t *testing.T) {
			db.raw = tc.raw
			cursor := int64(8)
			if tc.name == "cursor not exclusive" {
				cursor = 7
			}
			w := httptest.NewRecorder()
			f.ListCaptainVehicleRegistry(w, httptest.NewRequest(http.MethodGet, "/", nil), httpapi.ListCaptainVehicleRegistryParams{Before: &cursor})
			if w.Code != 503 {
				t.Fatalf("HTTP %d, want 503: %s", w.Code, w.Body)
			}
		})
	}
}

func TestVehicleRegistryMutationReceipts(t *testing.T) {
	db := &registryTestDB{t: t}
	f := registryHandler(db)
	update := func(w http.ResponseWriter, r *http.Request) { f.UpdateCaptainRegisteredVehicle(w, r, 7) }
	review := func(w http.ResponseWriter, r *http.Request) { f.ReviewRegisteredVehicle(w, r, 7) }
	for _, tc := range []struct {
		name, body, query string
		call              func(http.ResponseWriter, *http.Request)
		receipt           func() map[string]any
		badField          string
		badValue          any
	}{
		{"register", registryRegisterBody, "RegisterVehicle", f.RegisterCaptainVehicle, registryFixture, "plateNumber", "OTHER"},
		{"update", registryUpdateBody, "UpdateRegisteredVehicle", update, func() map[string]any { v := registryFixture(); v["revision"] = 2; return v }, "id", 8},
		{"review", registryReviewBody, "ReviewRegisteredVehicle", review, func() map[string]any {
			v := registryFixture()
			v["revision"] = 2
			v["verificationState"] = "verified"
			return v
		}, "verificationState", "pending"},
		{"duplicate review", registryDuplicateBody, "ReviewRegisteredVehicle", review, func() map[string]any {
			v := registryFixture()
			v["revision"] = 2
			v["verificationState"] = "duplicate"
			v["reviewNote"] = "Already registered"
			v["canonicalVehicleId"] = 19
			return v
		}, "canonicalVehicleId", 20},
	} {
		t.Run(tc.name, func(t *testing.T) {
			v := tc.receipt()
			db.raw = registryJSON(t, v)
			registryHTTP(t, tc.call, tc.body, 200)
			if !strings.HasPrefix(db.query, "-- name: "+tc.query+" :one") {
				t.Fatalf("wrong query %s", db.query)
			}
			if db.args[0] != (pgtype.UUID{Bytes: uuid.MustParse("88881000-0000-4000-8000-000000000001"), Valid: true}) ||
				db.args[1] != (pgtype.UUID{Bytes: uuid.MustParse(registryRequestID), Valid: true}) {
				t.Fatalf("subject or request identity lost: %v", db.args)
			}
			v[tc.badField] = tc.badValue
			db.raw = registryJSON(t, v)
			registryHTTP(t, tc.call, tc.body, 503)
		})
	}
	db.raw = `{"vehicleId":7,"revision":1}`
	registryHTTP(t, f.SelectCaptainRegisteredVehicle, registrySelectBody, 200)
	if !reflect.DeepEqual(db.args[2:], []any{int64(7), int64(0)}) {
		t.Fatalf("selection intent lost: %v", db.args)
	}
	for _, raw := range []string{
		`{"vehicleId":8,"revision":1}`, `{"vehicleId":7,"revision":2}`, `{"vehicleId":null,"revision":1}`,
		`{"vehicleId":7}`, `{"vehicleId":7,"revision":1,"extra":true}`,
		`{"vehicleId":8,"vehicleId":7,"revision":1}`,
	} {
		db.raw = raw
		registryHTTP(t, f.SelectCaptainRegisteredVehicle, registrySelectBody, 503)
	}
}

func TestVehicleRegistryMutationIntentBindings(t *testing.T) {
	db := &registryTestDB{t: t}
	f := registryHandler(db)
	subject := pgtype.UUID{Bytes: uuid.MustParse("88881000-0000-4000-8000-000000000001"), Valid: true}
	request := pgtype.UUID{Bytes: uuid.MustParse(registryRequestID), Valid: true}
	db.raw = registryJSON(t, registryFixture())
	registryHTTP(t, f.RegisterCaptainVehicle, registryRegisterBody, 200)
	if want := []any{subject, request, "car", "ABC-12", "Example", "Blue"}; !reflect.DeepEqual(db.args, want) {
		t.Fatalf("registration intent %v, want %v", db.args, want)
	}
	original := append([]any(nil), db.args...)
	registryHTTP(t, f.RegisterCaptainVehicle, registryRegisterBody, 200)
	if !reflect.DeepEqual(db.args, original) {
		t.Fatalf("retry changed registration intent: %v", db.args)
	}
	changed := strings.Replace(registryRegisterBody, "Blue", "Red", 1)
	v := registryFixture()
	v["color"] = "Red"
	db.raw = registryJSON(t, v)
	registryHTTP(t, f.RegisterCaptainVehicle, changed, 200)
	if db.args[1] != request || reflect.DeepEqual(db.args, original) || db.args[5] != "Red" {
		t.Fatalf("changed intent lost before owner conflict check: %v", db.args)
	}
	v = registryFixture()
	v["revision"] = 2
	db.raw = registryJSON(t, v)
	registryHTTP(t, func(w http.ResponseWriter, r *http.Request) { f.UpdateCaptainRegisteredVehicle(w, r, 7) }, registryUpdateBody, 200)
	if want := []any{subject, request, int64(7), int64(1), "car", "ABC-12", "Example", "Blue"}; !reflect.DeepEqual(db.args, want) {
		t.Fatalf("update intent %v, want %v", db.args, want)
	}
	v["verificationState"] = "duplicate"
	v["reviewNote"] = "Already registered"
	v["canonicalVehicleId"] = 19
	db.raw = registryJSON(t, v)
	registryHTTP(t, func(w http.ResponseWriter, r *http.Request) { f.ReviewRegisteredVehicle(w, r, 7) }, registryDuplicateBody, 200)
	want := []any{subject, request, int64(7), int64(1), "duplicate", "Already registered",
		pgtype.Text{String: "authority", Valid: true}, pgtype.Text{String: "ABC123", Valid: true},
		pgtype.Int8{Int64: 19, Valid: true}}
	if !reflect.DeepEqual(db.args, want) {
		t.Fatalf("review intent %v, want %v", db.args, want)
	}
}

func TestVehicleRegistryOwnerFailuresAndNullableProjection(t *testing.T) {
	db := &registryTestDB{t: t}
	f := registryHandler(db)
	for _, tc := range []struct {
		err    error
		raw    string
		status int
	}{
		{&pgconn.PgError{Code: "22023", Message: "private detail"}, "", 400},
		{&pgconn.PgError{Code: "22P02", Message: "private detail"}, "", 400},
		{&pgconn.PgError{Code: "42501", Message: "private detail"}, "", 403},
		{&pgconn.PgError{Code: "40001", Message: "private detail"}, "", 409},
		{&pgconn.PgError{Code: "23505", Message: "private detail"}, "", 409},
		{errors.New("private detail"), "", 503}, {nil, "null", 404}, {nil, "false", 503},
	} {
		db.err, db.raw = tc.err, tc.raw
		w := registryHTTP(t, f.RegisterCaptainVehicle, registryRegisterBody, tc.status)
		if strings.Contains(w.Body.String(), "private detail") {
			t.Fatal("database detail leaked")
		}
	}
	db.err = nil
	db.raw = "null"
	registryHTTP(t, func(w http.ResponseWriter, r *http.Request) { f.ReviewRegisteredVehicle(w, r, 7) }, registryReviewBody, 404)
	v := registryFixture()
	if _, ok := registryVehicle([]byte(registryJSON(t, v)), false); !ok {
		t.Fatal("valid nullable fields rejected")
	}
	for _, tc := range []struct {
		name     string
		change   func(map[string]any)
		operator bool
	}{
		{"missing nullable note", func(v map[string]any) { delete(v, "reviewNote") }, false},
		{"missing nullable canonical", func(v map[string]any) { delete(v, "canonicalVehicleId") }, false},
		{"private canonical on captain", func(v map[string]any) { v["verificationState"] = "duplicate"; v["canonicalVehicleId"] = 19 }, false},
		{"operator duplicate without canonical", func(v map[string]any) { v["verificationState"] = "duplicate" }, true},
		{"operator self duplicate", func(v map[string]any) { v["verificationState"] = "duplicate"; v["canonicalVehicleId"] = 7 }, true},
		{"operator canonical on verified", func(v map[string]any) { v["verificationState"] = "verified"; v["canonicalVehicleId"] = 19 }, true},
		{"identity revision ahead", func(v map[string]any) { v["identityRevision"] = 2 }, false},
		{"unsafe id", func(v map[string]any) { v["id"] = int64(9007199254740992) }, false},
		{"invalid timestamp", func(v map[string]any) { v["createdAt"] = "yesterday" }, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			v := registryFixture()
			tc.change(v)
			if _, ok := registryVehicle([]byte(registryJSON(t, v)), tc.operator); ok {
				t.Fatal("invalid projection accepted")
			}
		})
	}
	// The Captain receives a redacted canonical ID for a duplicate.
	v = registryFixture()
	v["verificationState"] = "duplicate"
	v["reviewNote"] = "Already registered"
	if _, ok := registryVehicle([]byte(registryJSON(t, v)), false); !ok {
		t.Fatal("redacted duplicate rejected")
	}
	raw := registryJSON(t, registryFixture())
	raw = strings.Replace(raw, `"id":7`, `"id":8,"id":7`, 1)
	if _, ok := registryVehicle([]byte(raw), false); ok {
		t.Fatal("duplicate response key accepted")
	}
}
