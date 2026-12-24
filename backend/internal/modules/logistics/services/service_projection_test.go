package services

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const currentProjectionFixture = `{"id":7,"customerPersonId":9,"revision":6,"status":"completed",` +
	`"description":"وصف","pickupAddress":null,"pickupLatitude":null,"pickupLongitude":null,` +
	`"dropoffAddress":null,"dropoffLatitude":null,"dropoffLongitude":null,"policy":{"code":"test"},` +
	`"documents":[],"quote":{"revision":3},"acceptedQuoteRevision":3,"acceptedAt":"2026-12-24T09:00:00Z",` +
	`"createdAt":"2026-12-24T08:00:00Z","updatedAt":"2026-12-24T11:00:00Z",` +
	`"executionStartedAt":"2026-12-24T10:00:00Z","executionCompletedAt":"2026-12-24T11:00:00Z"}`

const legacyProjectionFixture = `{"id":7,"customerPersonId":9,"revision":6,"status":"accepted",` +
	`"description":"وصف","pickupAddress":null,"pickupLatitude":null,"pickupLongitude":null,` +
	`"dropoffAddress":null,"dropoffLatitude":null,"dropoffLongitude":null,"policy":{"code":"test"},` +
	`"documents":[],"quote":{"revision":3},"acceptedQuoteRevision":3,"acceptedAt":"2026-12-24T09:00:00Z",` +
	`"createdAt":"2026-12-24T08:00:00Z","updatedAt":"2026-12-24T11:00:00Z"}`

func assertJSONEqual(t *testing.T, got []byte, want string) {
	t.Helper()
	var actual, expected any
	if err := json.Unmarshal(got, &actual); err != nil {
		t.Fatalf("invalid response %s: %v", got, err)
	}
	if err := json.Unmarshal([]byte(want), &expected); err != nil {
		t.Fatalf("invalid expected JSON: %v", err)
	}
	if !reflect.DeepEqual(actual, expected) {
		t.Fatalf("response %s; want %s", got, want)
	}
}

func TestLegacyServiceRequestProjection(t *testing.T) {
	for _, status := range []string{"requested", "quoted", "accepted", "cancelled", "in_progress", "completed"} {
		t.Run(status, func(t *testing.T) {
			// Extra fields must not escape the legacy allowlist.
			source := strings.Replace(currentProjectionFixture, `"status":"completed"`, `"status":"`+status+`"`, 1)
			source = strings.TrimSuffix(source, "}") + `,"operatorPersonId":123,"commandId":"private"}`
			got, err := legacyServiceProjection([]byte(source), singleServiceProjection)
			if err != nil {
				t.Fatal(err)
			}
			legacyStatus := status
			if status == "in_progress" || status == "completed" {
				legacyStatus = "accepted"
			}
			want := strings.Replace(legacyProjectionFixture, `"status":"accepted"`, `"status":"`+legacyStatus+`"`, 1)
			assertJSONEqual(t, got, want)
		})
	}
	for _, source := range []string{`null`, `{}`, `{"status":"unknown"}`, strings.Replace(currentProjectionFixture, `"id":7,`, "", 1)} {
		if _, err := legacyServiceProjection([]byte(source), singleServiceProjection); err == nil {
			t.Fatalf("invalid request projection accepted: %s", source)
		}
	}
}

func TestLegacyServiceRequestPageProjection(t *testing.T) {
	for _, tt := range []struct {
		source, want string
		valid        bool
	}{
		{`{"items":[],"more":false,"private":"hidden"}`, `{"items":[],"more":false}`, true},
		{`{"items":null,"more":false}`, "", false},
		{`{"items":[],"more":null}`, "", false},
		{`{"items":[],"more":"false"}`, "", false},
		{`{"items":[{}],"more":false}`, "", false},
	} {
		got, err := legacyServiceProjection([]byte(tt.source), pageServiceProjection)
		if (err == nil) != tt.valid {
			t.Fatalf("source=%s err=%v", tt.source, err)
		}
		if tt.valid {
			assertJSONEqual(t, got, tt.want)
		}
	}
}

func TestExecutionProjectionIsAlwaysCurrent(t *testing.T) {
	const command = `{"commandId":"12345678-1234-4234-8234-123456789abc","revision":4,"action":"start"}`
	for _, version := range []string{"", "2", "1"} {
		t.Run("version="+version, func(t *testing.T) {
			db := &testDB{result: []byte(executionTestReceipt("start", "in_progress", 5, 5, false))}
			r := requestBody(command)
			r.Header.Del(serviceProjectionHeader)
			if version != "" {
				r.Header.Set(serviceProjectionHeader, version)
			}
			w := httptest.NewRecorder()
			New(db, authorized, authorized).RecordOperatorServiceExecution(w, r, 7)
			if w.Code != http.StatusOK || db.calls != 1 {
				t.Fatalf("status=%d calls=%d", w.Code, db.calls)
			}
			assertJSONEqual(t, w.Body.Bytes(), string(db.result))
		})
	}
}

func TestServiceRequestProjectionAcrossHandlers(t *testing.T) {
	const create = `{"requestId":"12345678-1234-4234-8234-123456789abc","policyCode":"test_service","policyRevision":1,"description":"وصف"}`
	const document = `{"revision":1,"requestId":"12345678-1234-4234-8234-123456789abc","kind":"permit","base64":"JVBERi0xLjcgc3ludGhldGljICUlRU9G"}`
	const quote = `{"revision":1,"requestId":"12345678-1234-4234-8234-123456789abc","amountMinor":0,"currency":"YER","scope":"نطاق","expiresAt":"2027-01-01T00:00:00Z"}`
	const transition = `{"revision":1}`
	key := uuid.MustParse("12345678-1234-4234-8234-123456789abc")
	tests := []struct {
		name, body string
		page       bool
		call       func(*Services, http.ResponseWriter, *http.Request)
	}{
		{"create", create, false, func(a *Services, w http.ResponseWriter, r *http.Request) {
			a.CreateCustomerServiceRequest(w, r, httpapi.CreateCustomerServiceRequestParams{})
		}},
		{"customer list", "", true, func(a *Services, w http.ResponseWriter, r *http.Request) {
			a.ListCustomerServiceRequests(w, r, httpapi.ListCustomerServiceRequestsParams{})
		}},
		{"operator list", "", true, func(a *Services, w http.ResponseWriter, r *http.Request) {
			a.ListOperatorServiceRequests(w, r, httpapi.ListOperatorServiceRequestsParams{})
		}},
		{"customer detail", "", false, func(a *Services, w http.ResponseWriter, r *http.Request) {
			a.GetCustomerServiceRequest(w, r, 7, httpapi.GetCustomerServiceRequestParams{})
		}},
		{"customer lookup", "", false, func(a *Services, w http.ResponseWriter, r *http.Request) {
			a.GetCustomerServiceRequestByRequestId(w, r, key, httpapi.GetCustomerServiceRequestByRequestIdParams{})
		}},
		{"operator detail", "", false, func(a *Services, w http.ResponseWriter, r *http.Request) {
			a.GetOperatorServiceRequest(w, r, 7, httpapi.GetOperatorServiceRequestParams{})
		}},
		{"upload", document, false, func(a *Services, w http.ResponseWriter, r *http.Request) {
			a.UploadCustomerServiceDocument(w, r, 7, httpapi.UploadCustomerServiceDocumentParams{})
		}},
		{"quote", quote, false, func(a *Services, w http.ResponseWriter, r *http.Request) {
			a.QuoteOperatorServiceRequest(w, r, 7, httpapi.QuoteOperatorServiceRequestParams{})
		}},
		{"accept", transition, false, func(a *Services, w http.ResponseWriter, r *http.Request) {
			a.AcceptCustomerServiceQuote(w, r, 7, httpapi.AcceptCustomerServiceQuoteParams{})
		}},
		{"cancel", transition, false, func(a *Services, w http.ResponseWriter, r *http.Request) {
			a.CancelCustomerServiceRequest(w, r, 7, httpapi.CancelCustomerServiceRequestParams{})
		}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			current, legacy := currentProjectionFixture, legacyProjectionFixture
			if tt.page {
				current = `{"items":[` + current + `],"more":true}`
				legacy = `{"items":[` + legacy + `],"more":true}`
			}
			for _, version := range []string{"", "2", "1", "2, 2", "duplicate"} {
				t.Run("version="+version, func(t *testing.T) {
					db := &testDB{result: []byte(current)}
					r := requestBody(tt.body)
					r.Header.Del(serviceProjectionHeader)
					if version == "duplicate" {
						r.Header.Add(serviceProjectionHeader, "2")
						r.Header.Add(serviceProjectionHeader, "2")
					} else if version != "" {
						r.Header.Set(serviceProjectionHeader, version)
					}
					w := httptest.NewRecorder()
					tt.call(New(db, authorized, authorized), w, r)
					if version != "" && version != "2" {
						if w.Code != http.StatusBadRequest || db.calls != 0 {
							t.Fatalf("invalid version reached storage: status=%d calls=%d", w.Code, db.calls)
						}
						return
					}
					if w.Code != http.StatusOK || db.calls != 1 || w.Header().Get("Vary") != serviceProjectionHeader || w.Header().Get("Cache-Control") != "no-store" {
						t.Fatalf("status=%d calls=%d headers=%v body=%s", w.Code, db.calls, w.Header(), w.Body.Bytes())
					}
					if version == "2" {
						assertJSONEqual(t, w.Body.Bytes(), current)
					} else {
						assertJSONEqual(t, w.Body.Bytes(), legacy)
					}
				})
			}
		})
	}
}
