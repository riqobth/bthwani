package content

import (
	"encoding/json"
	"github.com/jackc/pgx/v5/pgtype"
	"net/http"
	"strings"
	"time"

	"github.com/riqobth/bthwani/backend/internal/modules/content/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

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

func validBannerPlacement(placement httpapi.BannerPlacement) bool {
	return placement == httpapi.BannerPlacementDiscovery || placement == httpapi.BannerPlacementDiscoveryOffers || placement == httpapi.BannerPlacementReservations
}

func validBannerDestination(placement httpapi.BannerPlacement, destination httpapi.BannerDestination) bool {
	validID := func(id *int64) bool { return id != nil && httpapi.ValidSafeID(*id) }
	noIDs := destination.StoreId == nil && destination.OfferId == nil
	switch placement {
	case httpapi.BannerPlacementDiscovery:
		switch destination.Kind {
		case httpapi.BannerDestinationKindNone, httpapi.BannerDestinationKindBrowse, httpapi.BannerDestinationKindParcels,
			httpapi.BannerDestinationKindRides, httpapi.BannerDestinationKindMarket, httpapi.BannerDestinationKindReservations:
			return noIDs
		case httpapi.BannerDestinationKindStore:
			return validID(destination.StoreId) && destination.OfferId == nil
		}
	case httpapi.BannerPlacementDiscoveryOffers:
		return destination.Kind == httpapi.BannerDestinationKindStore && validID(destination.StoreId) && destination.OfferId == nil
	case httpapi.BannerPlacementReservations:
		switch destination.Kind {
		case httpapi.BannerDestinationKindNone:
			return noIDs
		case httpapi.BannerDestinationKindReservationOffer:
			return validID(destination.StoreId) && validID(destination.OfferId)
		}
	}
	return false
}

func (a Content) ListPublishedBanners(w http.ResponseWriter, r *http.Request, params httpapi.ListPublishedBannersParams) {
	query := r.URL.Query()
	if len(query) != 1 || len(query["placement"]) != 1 || query.Get("placement") != string(params.Placement) || !validBannerPlacement(params.Placement) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ListPublishedBanners(r.Context(), string(params.Placement))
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
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	var body httpapi.CreateMerchandisingBannerInput
	if !decodeBannerBody(w, r, &body) {
		return
	}
	title := strings.TrimSpace(body.Title)
	if title == "" || !body.Placement.Valid() || !validBannerPlacement(body.Placement) || !validBannerDestination(body.Placement, body.Destination) || !body.Tone.Valid() || !body.Status.Valid() ||
		body.SortOrder < 0 || body.SortOrder > 10000 {
		httpapi.WriteError(w, 400)
		return
	}
	destination, err := json.Marshal(body.Destination)
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorCreateBanner(r.Context(), queries.OperatorCreateBannerParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestID: pgtype.UUID{Bytes: [16]byte(body.RequestId), Valid: true},
		Placement: string(body.Placement), Title: title, Subtitle: strings.TrimSpace(body.Subtitle),
		CtaLabel: strings.TrimSpace(body.CtaLabel), Destination: destination, Tone: string(body.Tone),
		Status: string(body.Status), SortOrder: body.SortOrder,
	})
	if err != nil {
		if httpapi.PGCode(err) == "22023" {
			httpapi.WriteError(w, 400)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	if string(raw) == `"409"` {
		httpapi.WriteError(w, 409)
		return
	}
	var result struct {
		Outcome string                      `json:"outcome"`
		Banner  httpapi.MerchandisingBanner `json:"banner"`
	}
	if json.Unmarshal(raw, &result) != nil || (result.Outcome != "created" && result.Outcome != "replayed") || result.Banner.Id < 1 {
		httpapi.WriteError(w, 503)
		return
	}
	status := http.StatusCreated
	if result.Outcome == "replayed" {
		status = http.StatusOK
	}
	httpapi.WriteJSON(w, status, result.Banner)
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
	if body.Revision < 1 || title == "" || !body.Placement.Valid() || !validBannerPlacement(body.Placement) || !validBannerDestination(body.Placement, body.Destination) || !body.Tone.Valid() || !body.Status.Valid() ||
		body.SortOrder < 0 || body.SortOrder > 10000 {
		httpapi.WriteError(w, 400)
		return
	}
	destination, err := json.Marshal(body.Destination)
	if err != nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorUpdateBanner(r.Context(), queries.OperatorUpdateBannerParams{
		TargetID:         id,
		ExpectedRevision: body.Revision,
		Placement:        string(body.Placement),
		Title:            title,
		Subtitle:         strings.TrimSpace(body.Subtitle),
		CtaLabel:         strings.TrimSpace(body.CtaLabel),
		Destination:      destination,
		Tone:             string(body.Tone),
		Status:           string(body.Status),
		SortOrder:        body.SortOrder,
	})
	if err != nil {
		switch httpapi.PGCode(err) {
		case "40001":
			httpapi.WriteError(w, 409)
		case "22023":
			httpapi.WriteError(w, 400)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if string(raw) == `"409"` {
		httpapi.WriteError(w, 409)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var result struct {
		Outcome string                      `json:"outcome"`
		Banner  httpapi.MerchandisingBanner `json:"banner"`
	}
	if json.Unmarshal(raw, &result) != nil || result.Outcome != "updated" || result.Banner.Id != id {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result.Banner)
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
		switch httpapi.PGCode(err) {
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
		switch httpapi.PGCode(err) {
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
