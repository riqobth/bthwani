package main

import (
	"errors"
	"io"
	"net/http"
	"regexp"
	"strconv"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	fulfillmentqueries "github.com/riqobth/bthwani/backend/internal/modules/fulfillment/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var handoffPattern = regexp.MustCompile("^[0-9a-f]{8}$")

func (a api) ListCaptainTasks(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.subject(w, r)
	if !ok {
		return
	}
	rows, err := a.fulfillmentQueries.CaptainTasks(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		reject(w, 503)
		return
	}
	tasks := make([]httpapi.CaptainTask, 0, len(rows))
	for _, row := range rows {
		task := httpapi.CaptainTask{OrderId: row.OrderID, StoreId: row.StoreID, Stage: httpapi.DeliveryStatus(row.Stage), Revision: strconv.FormatInt(row.Revision, 10)}
		if row.Stage == "offered" {
			task.OfferSeconds = &row.OfferSeconds
		}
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
	next, err := a.fulfillmentQueries.DeliveryAction(r.Context(), fulfillmentqueries.DeliveryActionParams{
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

func (a api) GetCaptainAvailability(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.subject(w, r)
	if !ok {
		return
	}
	row, err := a.fulfillmentQueries.CaptainAvailability(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		reject(w, 404)
	case err != nil:
		reject(w, 503)
	default:
		respond(w, 200, httpapi.CaptainAvailability{Revision: strconv.FormatInt(row.AvailabilityRevision, 10), RemainingSeconds: row.RemainingSeconds})
	}
}

func decodeAvailability(body io.Reader) (int64, int32, bool) {
	fields, valid := decodeObjectFields(body, 4096, "minutes", "revision")
	raw, _ := fields["revision"].(string)
	revision, err := strconv.ParseInt(raw, 10, 64)
	minutes, ok := parseStrictInt32(fields["minutes"], 0, 1440)
	return revision, minutes, valid && ok && err == nil && revision > 0 && strconv.FormatInt(revision, 10) == raw
}

func (a api) SetCaptainAvailability(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.subject(w, r)
	if !ok {
		return
	}
	expected, minutes, valid := decodeAvailability(r.Body)
	if !validJSONContentType(r) || !valid {
		reject(w, 400)
		return
	}
	next, err := a.fulfillmentQueries.SetCaptainAvailability(r.Context(), fulfillmentqueries.SetCaptainAvailabilityParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Expected: expected, DurationMinutes: minutes,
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
