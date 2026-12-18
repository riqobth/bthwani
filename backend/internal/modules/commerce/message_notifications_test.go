package commerce

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type messageNotificationRow struct {
	queries.DBTX
	payload string
	status  int32
	err     error
}

func (r messageNotificationRow) QueryRow(context.Context, string, ...any) pgx.Row { return r }
func (r messageNotificationRow) Scan(dest ...any) error {
	if r.err != nil {
		return r.err
	}
	switch dst := dest[0].(type) {
	case *[]byte:
		*dst = []byte(r.payload)
	case *int32:
		*dst = r.status
	default:
		return errors.New("unexpected notification result")
	}
	return nil
}

func notificationSubject(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	if r.Header.Get("Authorization") == "" {
		httpapi.WriteError(w, http.StatusUnauthorized)
		return uuid.Nil, false
	}
	return uuid.MustParse("10000000-0000-4000-8000-000000000001"), true
}

func TestNotificationPagesFailClosedOnInvalidEvidence(t *testing.T) {
	before := int64(12)
	unread := func(a Commerce, w http.ResponseWriter, r *http.Request) {
		a.ListStoreMessageNotifications(w, r, 8, httpapi.ListStoreMessageNotificationsParams{Before: &before})
	}
	history := func(a Commerce, w http.ResponseWriter, r *http.Request) {
		a.ListCustomerMessageHistory(w, r, httpapi.ListCustomerMessageHistoryParams{Before: &before})
	}
	for _, tc := range []struct {
		name, query string
		row         messageNotificationRow
		call        func(Commerce, http.ResponseWriter, *http.Request)
		want        int
	}{
		{"duplicate unread cutoff", "?before=12&before=12", messageNotificationRow{}, unread, 400},
		{"duplicate history cutoff", "?before=12&before=12", messageNotificationRow{}, history, 400},
		{"unread storage outage", "", messageNotificationRow{err: errors.New("private fixture error")}, unread, 503},
		{"history storage outage", "", messageNotificationRow{err: errors.New("private fixture error")}, history, 503},
		{"history not owned", "", messageNotificationRow{payload: "404"}, history, 404},
		{"null unread items", "", messageNotificationRow{payload: `{"items":null,"more":false}`}, unread, 503},
		{"empty history falsely signals more", "", messageNotificationRow{payload: `{"items":[],"more":true}`}, history, 503},
		{"unread repeats exclusive cutoff", "", messageNotificationRow{payload: `{"items":[{"orderId":8,"latestId":12,"count":1}],"more":false}`}, unread, 503},
		{"history repeats exclusive cutoff", "", messageNotificationRow{payload: `{"items":[{"orderId":8,"id":12,"sentAt":"2026-01-01T00:00:00Z","read":true}],"more":false}`}, history, 503},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a := Commerce{queries: queries.New(tc.row), requireLinkedSubject: notificationSubject}
			w, r := httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, "/"+tc.query, nil)
			r.Header.Set("Authorization", "fixture")
			tc.call(a, w, r)
			if w.Code != tc.want || strings.Contains(w.Body.String(), "private fixture") {
				t.Fatalf("status %d, want %d; body %q", w.Code, tc.want, w.Body.String())
			}
		})
	}
}

func TestMarkMessagesDoesNotAcceptAmbiguousEvidence(t *testing.T) {
	for _, tc := range []struct {
		name, json string
		row        messageNotificationRow
		store      int64
		auth       bool
		want       int
	}{
		{"signed out", `{"throughId":12}`, messageNotificationRow{}, 8, false, 401},
		{"invalid store", `{"throughId":12}`, messageNotificationRow{}, 0, true, 400},
		{"fractional through marker", `{"throughId":12.5}`, messageNotificationRow{}, 8, true, 400},
		{"duplicate through marker", `{"throughId":12,"throughId":13}`, messageNotificationRow{}, 8, true, 400},
		{"storage outage", `{"throughId":12}`, messageNotificationRow{err: errors.New("private fixture error")}, 8, true, 503},
		{"marker not owned", `{"throughId":12}`, messageNotificationRow{status: 404}, 8, true, 404},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a := Commerce{queries: queries.New(tc.row), requireLinkedSubject: notificationSubject}
			w, r := httptest.NewRecorder(), httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tc.json))
			r.Header.Set("Content-Type", "application/json")
			if tc.auth {
				r.Header.Set("Authorization", "fixture")
			}
			a.MarkStoreMessagesRead(w, r, tc.store, 9)
			if w.Code != tc.want || strings.Contains(w.Body.String(), "private fixture") {
				t.Fatalf("status %d, want %d; body %q", w.Code, tc.want, w.Body.String())
			}
		})
	}
}
