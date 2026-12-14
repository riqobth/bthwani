package main

import (
	"net/http"
	"regexp"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var handoffPattern = regexp.MustCompile("^[0-9a-f]{8}$")

func (a api) ListCaptainTasks(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.subject(w, r)
	if !ok {
		return
	}
	rows, err := a.q.CaptainTasks(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		reject(w, 503)
		return
	}
	tasks := make([]httpapi.CaptainTask, 0, len(rows))
	for _, row := range rows {
		task := httpapi.CaptainTask{OrderId: row.OrderID, StoreId: row.StoreID, Stage: httpapi.DeliveryStatus(row.Stage), Revision: strconv.FormatInt(row.Revision, 10)}
		if row.HandoffCode != "" {
			task.HandoffCode = &row.HandoffCode
		}
		tasks = append(tasks, task)
	}
	respond(w, 200, tasks)
}

func (a api) TransitionDelivery(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.subject(w, r)
	if !ok {
		return
	}
	if !validID(id) || !validJSONContentType(r) {
		reject(w, 400)
		return
	}
	fields, valid := allowedStringFields(r.Body, 4096, "action", "revision", "handoffCode")
	action, rev, ok := parseAction[httpapi.DeliveryInputAction](fields)
	code, present := fields["handoffCode"]
	if !valid || !ok || present != (action == httpapi.Receive) || (present && !handoffPattern.MatchString(code)) {
		reject(w, 400)
		return
	}
	next, err := a.q.DeliveryAction(r.Context(), queries.DeliveryActionParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: id, Expected: rev, Action: string(action), Proof: code,
	})
	switch {
	case err != nil:
		reject(w, 503)
	case next == 0:
		reject(w, 404)
	case next < 0:
		reject(w, 409)
	default:
		respond(w, 200, httpapi.DeliveryResult{Revision: strconv.FormatInt(next, 10)})
	}
}
