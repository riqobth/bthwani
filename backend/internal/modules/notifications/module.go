package notifications

import (
	"net/http"
	"regexp"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/notifications/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type Notifications struct {
	queries              *queries.Queries
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New(db *pgxpool.Pool, require func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Notifications {
	return &Notifications{queries: queries.New(db), requireLinkedSubject: require}
}

var tokenPattern = regexp.MustCompile(`^[A-Za-z0-9_:-]+$`)

func (a *Notifications) RegisterAndroidPushDevice(w http.ResponseWriter, r *http.Request, id uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if id == uuid.Nil || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStringFields(r.Body, 8192, "role", "token")
	role, token := fields["role"], fields["token"]
	if !ok || (role != "customer" && role != "merchant" && role != "captain") || (len(token) < 20 || len(token) > 4096 || !tokenPattern.MatchString(token)) {
		httpapi.WriteError(w, 400)
		return
	}
	status, err := a.queries.RegisterAndroid(r.Context(), queries.RegisterAndroidParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Installation: pgtype.UUID{Bytes: id, Valid: true}, Role: role, Token: token})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if status != 200 {
		httpapi.WriteError(w, int(status))
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, map[string]string{"state": "registered"})
}

func (a *Notifications) RemoveAndroidPushDevice(w http.ResponseWriter, r *http.Request, id uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if id == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	status, err := a.queries.RemoveAndroid(r.Context(), queries.RemoveAndroidParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Installation: pgtype.UUID{Bytes: id, Valid: true}})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if status != 200 {
		httpapi.WriteError(w, int(status))
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, map[string]string{"state": "removed"})
}
