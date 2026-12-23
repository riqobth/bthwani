package content

import (
	"encoding/json"
	"errors"
	"github.com/jackc/pgx/v5/pgtype"
	"net/http"
	"regexp"
	"strings"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/riqobth/bthwani/backend/internal/modules/content/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var validStoreRoute = regexp.MustCompile(`^store:[1-9][0-9]*$`)

func decodeBannerBody(w http.ResponseWriter, r *http.Request, dst any) bool {
	if r.Body == nil {
		httpapi.WriteError(w, 400)
		return false
	}
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4<<10))
	dec.DisallowUnknownFields()
	if dec.Decode(dst) != nil {
		httpapi.WriteError(w, 400)
		return false
	}
	return true
}

func bannerPgCode(err error) string {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		return pgErr.Code
	}
	return ""
}

func validTargetRoute(route string) bool {
	switch route {
	case "none", "browse", "parcels", "rides":
		return true
	default:
		return validStoreRoute.MatchString(route)
	}
}

func (a Content) ListPublishedBanners(w http.ResponseWriter, r *http.Request) {
	raw, err := a.queries.ListPublishedBanners(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var rows []httpapi.MerchandisingBanner
	if json.Unmarshal(raw, &rows) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, rows)
}

func (a Content) ListOperatorBanners(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	raw, err := a.queries.OperatorListBanners(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var rows []httpapi.MerchandisingBanner
	if json.Unmarshal(raw, &rows) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, rows)
}

func (a Content) CreateOperatorBanner(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	var body httpapi.CreateMerchandisingBannerInput
	if !decodeBannerBody(w, r, &body) {
		return
	}
	title := strings.TrimSpace(body.Title)
	target := strings.TrimSpace(body.TargetRoute)
	if title == "" || !validTargetRoute(target) || !body.Tone.Valid() || !body.Status.Valid() ||
		body.SortOrder < 0 || body.SortOrder > 10000 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorCreateBanner(r.Context(), queries.OperatorCreateBannerParams{
		Title:       title,
		Subtitle:    strings.TrimSpace(body.Subtitle),
		CtaLabel:    strings.TrimSpace(body.CtaLabel),
		TargetRoute: target,
		Tone:        string(body.Tone),
		Status:      string(body.Status),
		SortOrder:   body.SortOrder,
	})
	if err != nil {
		if bannerPgCode(err) == "22023" {
			httpapi.WriteError(w, 400)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	var created httpapi.MerchandisingBanner
	if json.Unmarshal(raw, &created) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 201, created)
}

func (a Content) UpdateOperatorBanner(w http.ResponseWriter, r *http.Request, id int64) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.UpdateMerchandisingBannerInput
	if !decodeBannerBody(w, r, &body) {
		return
	}
	title := strings.TrimSpace(body.Title)
	target := strings.TrimSpace(body.TargetRoute)
	if body.Revision < 1 || title == "" || !validTargetRoute(target) || !body.Tone.Valid() || !body.Status.Valid() ||
		body.SortOrder < 0 || body.SortOrder > 10000 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorUpdateBanner(r.Context(), queries.OperatorUpdateBannerParams{
		TargetID:         id,
		ExpectedRevision: body.Revision,
		Title:            title,
		Subtitle:         strings.TrimSpace(body.Subtitle),
		CtaLabel:         strings.TrimSpace(body.CtaLabel),
		TargetRoute:      target,
		Tone:             string(body.Tone),
		Status:           string(body.Status),
		SortOrder:        body.SortOrder,
	})
	if err != nil {
		switch bannerPgCode(err) {
		case "40001":
			httpapi.WriteError(w, 409)
		case "22023":
			httpapi.WriteError(w, 400)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var updated httpapi.MerchandisingBanner
	if json.Unmarshal(raw, &updated) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, updated)
}

func (a Content) MoveOperatorBanner(w http.ResponseWriter, r *http.Request, id int64) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.MoveOperatorBannerInput
	if !decodeBannerBody(w, r, &body) {
		return
	}
	if !body.Direction.Valid() || !httpapi.ValidSafeID(body.Revision) ||
		!httpapi.ValidSafeID(body.NeighborId) || !httpapi.ValidSafeID(body.NeighborRevision) || body.NeighborId == id {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.MoveOperatorBanner(r.Context(), queries.MoveOperatorBannerParams{
		Target: id, Expected: body.Revision, Neighbor: body.NeighborId,
		NeighborExpected: body.NeighborRevision, Direction: string(body.Direction),
	})
	if err != nil {
		switch bannerPgCode(err) {
		case "40001":
			httpapi.WriteError(w, 409)
		case "22023":
			httpapi.WriteError(w, 400)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var rows []httpapi.MerchandisingBanner
	if json.Unmarshal(raw, &rows) != nil || rows == nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, rows)
}

// ScheduleOperatorBanner changes only the publication window.
func (a Content) ScheduleOperatorBanner(w http.ResponseWriter, r *http.Request, id int64) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	var fields map[string]json.RawMessage
	if !decodeBannerBody(w, r, &fields) {
		return
	}
	var body httpapi.ScheduleOperatorBannerInput
	raw, err := json.Marshal(fields)
	if err != nil || len(fields) != 3 || fields["revision"] == nil || fields["startsAt"] == nil || fields["endsAt"] == nil ||
		json.Unmarshal(raw, &body) != nil || !httpapi.ValidSafeID(body.Revision) ||
		(body.StartsAt != nil && (body.StartsAt.Year() < 1 || body.StartsAt.Year() > 9999)) ||
		(body.EndsAt != nil && (body.EndsAt.Year() < 1 || body.EndsAt.Year() > 9999)) ||
		(body.StartsAt != nil && body.EndsAt != nil && !body.StartsAt.Before(*body.EndsAt)) {
		httpapi.WriteError(w, 400)
		return
	}
	timestamp := func(t *time.Time) pgtype.Timestamptz {
		if t == nil {
			return pgtype.Timestamptz{}
		}
		return pgtype.Timestamptz{Time: t.UTC(), Valid: true}
	}
	result, err := a.queries.ScheduleOperatorBanner(r.Context(), queries.ScheduleOperatorBannerParams{
		Target: id, Expected: body.Revision, Starts: timestamp(body.StartsAt), Ends: timestamp(body.EndsAt),
	})
	if err != nil {
		switch bannerPgCode(err) {
		case "40001":
			httpapi.WriteError(w, 409)
		case "22023":
			httpapi.WriteError(w, 400)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(result) == 0 || string(result) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var banner httpapi.MerchandisingBanner
	if json.Unmarshal(result, &banner) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, banner)
}
