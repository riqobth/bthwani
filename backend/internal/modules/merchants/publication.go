package merchants

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeReviewDecision(body io.Reader) (httpapi.StoreReviewDecision, int64, bool) {
	var out httpapi.StoreReviewDecision
	f, ok := httpapi.DecodeStringFields(body, 4096, "decision", "revision", "note")
	if !ok {
		return out, 0, false
	}
	revision, err := strconv.ParseInt(f["revision"], 10, 64)
	decision := httpapi.StoreReviewDecisionDecision(f["decision"])
	note := f["note"]
	if err != nil || revision < 1 || strconv.FormatInt(revision, 10) != f["revision"] ||
		!decision.Valid() || !httpapi.ValidTextField(note, 240) ||
		(decision == httpapi.ReturnToDraft && note == "") {
		return out, 0, false
	}
	return httpapi.StoreReviewDecision{
		Decision: decision,
		Revision: f["revision"],
		Note:     note,
	}, revision, true
}

func submissionFromReviewable(v merchantsqueries.GetReviewableStoreRow) httpapi.StoreSubmission {
	return httpapi.StoreSubmission{
		Id:         v.ID,
		Name:       v.Name,
		City:       v.City,
		Address:    v.Address,
		Activity:   v.Activity,
		CategoryId: categoryIDPointer(v.CategoryID),
		Stage:      httpapi.StoreSubmissionStage(v.Stage),
		Revision:   strconv.FormatInt(v.Revision, 10),
		ReviewNote: v.ReviewNote,
	}
}

func (a Merchants) ListStoreSubmissions(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	rows, err := a.queries.ListStoreSubmissions(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.StoreSubmission, 0, len(rows))
	for _, v := range rows {
		out = append(out, submissionFromReviewable(merchantsqueries.GetReviewableStoreRow(v)))
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Merchants) DecideStoreSubmission(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, revision, ok := decodeReviewDecision(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	next, err := a.queries.ReviewSubmission(r.Context(), merchantsqueries.ReviewSubmissionParams{
		OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true},
		Target:          id,
		Expected:        revision,
		Decision:        string(input.Decision),
		Note:            input.Note,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == -2:
		httpapi.WriteError(w, 403)
	case next == 0:
		httpapi.WriteError(w, 404)
	case next < 0:
		httpapi.WriteError(w, 409)
	default:
		row, err := a.queries.GetReviewableStore(r.Context(), id)
		if errors.Is(err, pgx.ErrNoRows) {
			httpapi.WriteError(w, 404)
			return
		}
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		httpapi.WriteJSON(w, 200, submissionFromReviewable(row))
	}
}

func ratingProjection(raw string, storeID int64) *struct {
	Count int64 `json:"count"`
	Total int64 `json:"total"`
} {
	if raw == "" || raw == "404" {
		return nil
	}
	var parsed struct {
		StoreId int64 `json:"storeId"`
		Count   int64 `json:"count"`
		Total   int64 `json:"total"`
	}
	if json.Unmarshal([]byte(raw), &parsed) != nil || parsed.StoreId != storeID || parsed.Count < 0 || parsed.Total < 0 || parsed.Total > parsed.Count*5 {
		return nil
	}
	return &struct {
		Count int64 `json:"count"`
		Total int64 `json:"total"`
	}{Count: parsed.Count, Total: parsed.Total}
}

func (a Merchants) ListDiscoverableStores(w http.ResponseWriter, r *http.Request, params httpapi.ListDiscoverableStoresParams) {
	rows, err := a.queries.ListDiscoverableStores(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.PublishedStore, 0, len(rows))
	for _, v := range rows {
		hours, ok := weeklyHoursFromJSON(v.WeeklyHours)
		serviceAreas, areasOK := serviceAreasProjection(v.ServiceAreas, params.IncludeServiceAreas)
		publishedAt, publishedOK := storePublicationTime(v.PublishedAt)
		location, locationOK := discoveryPoint(v.Latitude, v.Longitude)
		if !ok || !areasOK || !publishedOK || !locationOK || v.TimeZone != "Asia/Aden" {
			httpapi.WriteError(w, 503)
			return
		}
		if params.IncludePublicationTime == nil || !*params.IncludePublicationTime {
			publishedAt = nil
		}
		if params.IncludeDiscoveryLocation == nil || !*params.IncludeDiscoveryLocation {
			location = nil
		}
		storeDelivery, platformDelivery := deliverySourcesProjection(v.StoreDeliveryEnabled, v.PlatformDeliveryEnabled, params.IncludeDeliverySources)
		out = append(out, httpapi.PublishedStore{
			DiscoveryLocation:       location,
			PublishedAt:             publishedAt,
			Id:                      v.ID,
			Name:                    v.Name,
			City:                    v.City,
			Address:                 v.Address,
			Activity:                v.Activity,
			CategoryId:              categoryIDPointer(v.CategoryID),
			AcceptingOrders:         v.AcceptingOrders,
			PauseReason:             v.PauseReason,
			PickupEnabled:           v.PickupEnabled,
			DeliveryEnabled:         v.DeliveryEnabled,
			ScheduleEnabled:         v.ScheduleEnabled,
			OpenNow:                 v.OpenNow,
			TimeZone:                httpapi.PublishedStoreTimeZone(v.TimeZone),
			WeeklyHours:             hours,
			ServiceAreas:            serviceAreas,
			StoreDeliveryEnabled:    storeDelivery,
			PlatformDeliveryEnabled: platformDelivery,
			Rating:                  ratingProjection(v.RatingJson, v.ID),
		})
	}
	httpapi.WriteJSON(w, 200, out)
}

func storePublicationTime(value pgtype.Timestamptz) (*time.Time, bool) {
	if !value.Valid || value.InfinityModifier != pgtype.Finite || value.Time.IsZero() {
		return nil, false
	}
	instant := value.Time.UTC()
	return &instant, true
}

func (a Merchants) GetPublishedStore(w http.ResponseWriter, r *http.Request, id int64, params httpapi.GetPublishedStoreParams) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	v, err := a.queries.GetPublishedStore(r.Context(), merchantsqueries.GetPublishedStoreParams{ID: id, IncludeNextOpening: true})
	if errors.Is(err, pgx.ErrNoRows) {
		httpapi.WriteError(w, 404)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	hours, ok := weeklyHoursFromJSON(v.WeeklyHours)
	serviceAreas, areasOK := serviceAreasProjection(v.ServiceAreas, params.IncludeServiceAreas)
	publishedAt, publishedOK := storePublicationTime(v.PublishedAt)
	location, locationOK := discoveryPoint(v.Latitude, v.Longitude)
	if !ok || !areasOK || !publishedOK || !locationOK || v.TimeZone != "Asia/Aden" {
		httpapi.WriteError(w, 503)
		return
	}
	if params.IncludePublicationTime == nil || !*params.IncludePublicationTime {
		publishedAt = nil
	}
	if params.IncludeDiscoveryLocation == nil || !*params.IncludeDiscoveryLocation {
		location = nil
	}
	storeDelivery, platformDelivery := deliverySourcesProjection(v.StoreDeliveryEnabled, v.PlatformDeliveryEnabled, params.IncludeDeliverySources)
	var pickups *[]httpapi.PickupLocation
	var nextOpening *time.Time
	if v.NextOpeningAt != "" {
		instant, err := time.Parse(time.RFC3339, v.NextOpeningAt)
		if err != nil {
			httpapi.WriteError(w, 503)
			return
		}
		nextOpening = &instant
	}
	if params.IncludePickupLocations != nil && *params.IncludePickupLocations {
		raw, err := a.queries.PublicPickupLocations(r.Context(), id)
		var rows []httpapi.PickupLocation
		if err != nil || json.Unmarshal(raw, &rows) != nil || rows == nil || len(rows) > 30 {
			httpapi.WriteError(w, 503)
			return
		}
		pickups = &rows
	}

	metadata := storeSearchMetadata(v.ID, v.Name, v.Indexable)
	httpapi.WriteJSON(w, 200, httpapi.PublishedStore{
		DiscoveryLocation:       location,
		PublishedAt:             publishedAt,
		SearchMetadata:          &metadata,
		Indexable:               &v.Indexable,
		NextOpeningAt:           nextOpening,
		PickupLocations:         pickups,
		Id:                      v.ID,
		Name:                    v.Name,
		City:                    v.City,
		Address:                 v.Address,
		Activity:                v.Activity,
		CategoryId:              categoryIDPointer(v.CategoryID),
		AcceptingOrders:         v.AcceptingOrders,
		PauseReason:             v.PauseReason,
		PickupEnabled:           v.PickupEnabled,
		DeliveryEnabled:         v.DeliveryEnabled,
		ScheduleEnabled:         v.ScheduleEnabled,
		OpenNow:                 v.OpenNow,
		TimeZone:                httpapi.PublishedStoreTimeZone(v.TimeZone),
		WeeklyHours:             hours,
		ServiceAreas:            serviceAreas,
		StoreDeliveryEnabled:    storeDelivery,
		PlatformDeliveryEnabled: platformDelivery,
		Rating:                  ratingProjection(v.RatingJson, v.ID),
	})
}

// ListOperatorPublishedStores reads the same published Store population counted
// by platform analytics, including Stores outside marketplace discovery.
func (a Merchants) ListOperatorPublishedStores(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	rows, err := a.queries.ListOperatorPublishedStores(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.StoreSubmission, 0, len(rows))
	for _, row := range rows {
		out = append(out, submissionFromReviewable(merchantsqueries.GetReviewableStoreRow(row)))
	}
	httpapi.WriteJSON(w, 200, out)
}
