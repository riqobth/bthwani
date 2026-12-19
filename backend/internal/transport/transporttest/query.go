// Package transporttest exercises HTTP boundaries without a running database.
package transporttest

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

type JSONQuery struct {
	pgx.Tx // Unused methods deliberately fail if the handler tries another operation.
	read   func(string)
	body   string
	err    error
}

func (q JSONQuery) QueryRow(_ context.Context, statement string, _ ...any) pgx.Row {
	q.read(statement)
	return q
}

func (q JSONQuery) Scan(dest ...any) error {
	if q.err != nil {
		return q.err
	}
	*dest[0].(*[]byte) = []byte(q.body)
	return nil
}

func LinkedSubject(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
	return uuid.MustParse("88881000-0000-4000-8000-000000000001"), true
}

// CheckJSONQueryOutcome checks the translation of owner data and failures to HTTP.
// A nil-data scope result is distinct from a broken owner response or outage.
func CheckJSONQueryOutcome(t *testing.T, query, body string, absent int, ownerErrors map[string]int, handler func(JSONQuery) http.HandlerFunc) {
	t.Helper()
	type outcome struct {
		name, data string
		err        error
		status     int
	}
	outcomes := []outcome{
		{"storage unavailable", "", errors.New("synthetic storage outage"), http.StatusServiceUnavailable},
		{"invalid stored shape", `false`, nil, http.StatusServiceUnavailable},
	}
	if absent != 0 {
		outcomes = append(outcomes, outcome{"absent scope", "null", nil, absent})
	}
	for code, status := range ownerErrors {
		outcomes = append(outcomes, outcome{code, "", &pgconn.PgError{Code: code, Message: "synthetic storage detail"}, status})
	}
	for _, current := range outcomes {
		t.Run(current.name, func(t *testing.T) {
			reads := 0
			adapter := JSONQuery{body: current.data, err: current.err, read: func(statement string) {
				reads++
				if !strings.HasPrefix(statement, "-- name: "+query+" :one\n") {
					t.Fatalf("expected %s, got %s", query, strings.SplitN(statement, "\n", 2)[0])
				}
			}}
			method := http.MethodGet
			if body != "" {
				method = http.MethodPost
			}
			response := httptest.NewRecorder()
			handler(adapter)(response, httptest.NewRequest(method, "/", strings.NewReader(body)))
			if response.Code != current.status || reads != 1 {
				t.Fatalf("HTTP %d with %d queries, want HTTP %d with one query: %s", response.Code, reads, current.status, response.Body)
			}
			if strings.Contains(response.Body.String(), "synthetic storage") {
				t.Fatal("private storage error exposed to the caller")
			}
		})
	}
}
