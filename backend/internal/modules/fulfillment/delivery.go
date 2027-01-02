package fulfillment

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"regexp"
	"sort"
	"strconv"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	fulfillmentqueries "github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var handoffPattern = regexp.MustCompile("^[0-9a-f]{8}$")

func applyCaptainTaskBinding(row fulfillmentqueries.CaptainTasksRow, task *httpapi.CaptainTask) bool {
	if len(row.VehicleBinding) == 0 || string(row.VehicleBinding) == "null" {
		return true
	}
	var binding struct {
		VehicleID         int64 `json:"vehicleId"`
		SelectionRevision int64 `json:"selectionRevision"`
		IdentityRevision  int64 `json:"identityRevision"`
	}
	if json.Unmarshal(row.VehicleBinding, &binding) != nil ||
		binding.VehicleID < 1 || binding.VehicleID > 9007199254740991 ||
		binding.SelectionRevision < 1 || binding.SelectionRevision > 9007199254740991 ||
		binding.IdentityRevision < 1 || binding.IdentityRevision > 9007199254740991 ||
		(row.Stage == "offered" && (!row.Targeted.Valid || !row.Targeted.Bool)) ||
		(row.Stage != "offered" && row.Stage != "assigned" && row.Stage != "authorized" && row.Stage != "picked_up") {
		return false
	}
	task.VehicleId, task.SelectionRevision, task.IdentityRevision =
		&binding.VehicleID, &binding.SelectionRevision, &binding.IdentityRevision
	return true
}

func buildCaptainTask(row fulfillmentqueries.CaptainTasksRow, includeSource, includePickup bool) httpapi.CaptainTask {
	task := httpapi.CaptainTask{
		OrderId:  row.OrderID,
		StoreId:  row.StoreID,
		Stage:    httpapi.CaptainTaskStage(row.Stage),
		Revision: strconv.FormatInt(row.Revision, 10),
	}
	if row.OnTheWayRequest != "" && includeSource && row.DeliverySource.Valid && row.DeliverySource.String == "bthwani" && row.Stage != "offered" && !row.CustodyReturnAvailable {
		task.OnTheWayRequest = &row.OnTheWayRequest
	}
	if row.Stage == "offered" {
		task.OfferSeconds = &row.OfferSeconds
		if row.Targeted.Valid && row.Targeted.Bool {
			targeted := true
			task.Targeted = &targeted
		}
		if row.DeliveryServiceAreaID.Valid && row.DeliveryCityName.Valid && row.DeliveryServiceAreaName.Valid {
			task.DeliveryArea = &httpapi.DeliveryAreaSnapshot{
				ServiceAreaId:   row.DeliveryServiceAreaID.Int64,
				CityName:        row.DeliveryCityName.String,
				ServiceAreaName: row.DeliveryServiceAreaName.String,
			}
		}
	} else if (row.Stage == "assigned" || row.Stage == "authorized" || row.Stage == "picked_up") &&
		row.DeliveryServiceAreaID.Valid && row.DeliveryCityName.Valid && row.DeliveryServiceAreaName.Valid &&
		row.DeliveryAddress != "" && row.RecipientName != "" {
		task.DeliveryDestination = &httpapi.OrderDeliveryDestination{
			ServiceAreaId:   row.DeliveryServiceAreaID.Int64,
			CityName:        row.DeliveryCityName.String,
			ServiceAreaName: row.DeliveryServiceAreaName.String,
			Address:         row.DeliveryAddress,
			RecipientName:   row.RecipientName,
		}
	}
	if includeSource && row.DeliverySource.Valid {
		source := httpapi.DeliverySource(row.DeliverySource.String)
		task.DeliverySource = &source
	}
	if row.Stage == "picked_up" && row.HandoffCode != "" {
		task.HandoffCode = &row.HandoffCode
	}
	if row.DeliveryWindowStart.Valid && row.DeliveryWindowEnd.Valid {
		task.DeliveryWindow = &httpapi.DeliveryWindow{
			Start: row.DeliveryWindowStart.Time,
			End:   row.DeliveryWindowEnd.Time,
		}
	}
	if row.CustodyReturnAvailable {
		available := httpapi.CaptainTaskCustodyReturnAvailable(true)
		task.CustodyReturnAvailable = &available
	}
	if (includePickup || row.CustodyReturnAvailable) && (row.Stage == "assigned" || row.Stage == "authorized" || row.CustodyReturnAvailable) &&
		row.PickupStoreName != "" && row.PickupCity != "" && row.PickupAddress != "" {
		task.PickupLocation = &httpapi.CaptainPickupLocation{
			Name: row.PickupStoreName, City: row.PickupCity, Address: row.PickupAddress,
		}
	}
	return task
}

// Order active custody work before new offers. Offer expiry is still checked
// at acceptance and the client hides expired offers while the board is open.
func prioritizeCaptainTasks(tasks []httpapi.CaptainTask) {
	rank := map[httpapi.CaptainTaskStage]int{"picked_up": 0, "authorized": 1, "assigned": 2, "delivered": 3, "expired": 4, "offered": 5}
	sort.SliceStable(tasks, func(i, j int) bool {
		a, b := tasks[i], tasks[j]
		if rank[a.Stage] != rank[b.Stage] {
			return rank[a.Stage] < rank[b.Stage]
		}
		if a.Stage == "offered" && b.Stage == "offered" && a.OfferSeconds != nil && b.OfferSeconds != nil && *a.OfferSeconds != *b.OfferSeconds {
			return *a.OfferSeconds < *b.OfferSeconds
		}
		// Within a stage, dispatch the earliest accepted delivery window first.
		if a.DeliveryWindow != nil && b.DeliveryWindow != nil && !a.DeliveryWindow.End.Equal(b.DeliveryWindow.End) {
			return a.DeliveryWindow.End.Before(b.DeliveryWindow.End)
		}
		if a.DeliveryWindow != nil && b.DeliveryWindow == nil {
			return true
		}
		if a.DeliveryWindow == nil && b.DeliveryWindow != nil {
			return false
		}
		return a.OrderId < b.OrderId
	})
}

func (a Fulfillment) ListCaptainTasks(w http.ResponseWriter, r *http.Request, params httpapi.ListCaptainTasksParams) {
	subject, ok := a.subject(w, r)
	if !ok {
		return
	}
	rows, err := a.queries.CaptainTasks(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	tasks := make([]httpapi.CaptainTask, 0, len(rows))
	includeSource := params.IncludeDeliverySource != nil && *params.IncludeDeliverySource
	includePickup := params.IncludePickupLocation != nil && *params.IncludePickupLocation
	for _, row := range rows {
		// Held custody must never expose the customer's handoff or destination.
		if row.CustodyReturnAvailable && (row.Stage != "picked_up" || row.HandoffCode != "" ||
			row.DeliveryAddress != "" || row.RecipientName != "" ||
			(len(row.DeliveryPin) != 0 && string(row.DeliveryPin) != "null")) {
			httpapi.WriteError(w, 503)
			return
		}
		task := buildCaptainTask(row, includeSource, includePickup)
		if len(row.CashDue) > 0 && string(row.CashDue) != "null" {
			var due httpapi.OrderCashDue
			if json.Unmarshal(row.CashDue, &due) != nil || !httpapi.ValidSafeID(due.AmountMinor) ||
				!httpapi.ValidCurrencyCodeSyntax(due.Currency) {
				httpapi.WriteError(w, 503)
				return
			}
			task.CashDue = &due
		}
		var snapshotErr error
		task.AssignedVehicle, snapshotErr = httpapi.DecodeAssignedVehicle(row.AssignedVehicle)
		if snapshotErr != nil || (task.AssignedVehicle != nil && row.Stage == "offered") || !applyCaptainTaskBinding(row, &task) {
			httpapi.WriteError(w, 503)
			return
		}
		if task.DeliveryDestination != nil && len(row.DeliveryPin) > 0 && string(row.DeliveryPin) != "null" {
			var pin struct {
				Latitude  *float64 `json:"latitude"`
				Longitude *float64 `json:"longitude"`
			}
			if json.Unmarshal(row.DeliveryPin, &pin) != nil || pin.Latitude == nil || pin.Longitude == nil ||
				*pin.Latitude < -90 || *pin.Latitude > 90 || *pin.Longitude < -180 || *pin.Longitude > 180 {
				httpapi.WriteError(w, 503)
				return
			}
			task.DeliveryDestination.Latitude = pin.Latitude
			task.DeliveryDestination.Longitude = pin.Longitude
		}
		tasks = append(tasks, task)
	}
	prioritizeCaptainTasks(tasks)
	httpapi.WriteJSON(w, 200, tasks)
}

func (a Fulfillment) TransitionDelivery(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.subject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(r.Body, 4096,
		[]string{"action", "revision"},
		[]string{"handoffCode", "vehicleId", "selectionRevision", "identityRevision"},
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	strFields := map[string]string{}
	for _, k := range []string{"action", "revision", "handoffCode"} {
		if raw, exists := fields[k]; exists {
			s, ok := raw.(string)
			if !ok {
				httpapi.WriteError(w, 400)
				return
			}
			strFields[k] = s
		}
	}
	action, rev, ok := httpapi.ParseRevisionAction[httpapi.DeliveryInputAction](strFields)
	code, present := strFields["handoffCode"]
	_, hasVID := fields["vehicleId"]
	_, hasSRev := fields["selectionRevision"]
	_, hasIRev := fields["identityRevision"]
	hasVehicle := hasVID || hasSRev || hasIRev
	if !ok || present != (action == httpapi.DeliveryInputActionReceive) || (present && !handoffPattern.MatchString(code)) {
		httpapi.WriteError(w, 400)
		return
	}
	if hasVehicle && (!hasVID || !hasSRev || !hasIRev || action != httpapi.DeliveryInputActionClaim) {
		httpapi.WriteError(w, 400)
		return
	}
	var next int64
	var err error
	if hasVehicle {
		vid, okV := httpapi.ParseStrictInt64(fields["vehicleId"], 1, 9007199254740991)
		srev, okS := httpapi.ParseStrictInt64(fields["selectionRevision"], 1, 9007199254740991)
		irev, okI := httpapi.ParseStrictInt64(fields["identityRevision"], 1, 9007199254740991)
		if !okV || !okS || !okI {
			httpapi.WriteError(w, 400)
			return
		}
		next, err = a.queries.DeliveryActionWithVehicle(r.Context(), fulfillmentqueries.DeliveryActionWithVehicleParams{
			Subject:           pgtype.UUID{Bytes: subject, Valid: true},
			TargetOrder:       id,
			Expected:          rev,
			VehicleID:         vid,
			SelectionRevision: srev,
			IdentityRevision:  irev,
		})
	} else {
		next, err = a.queries.DeliveryAction(r.Context(), fulfillmentqueries.DeliveryActionParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: id, Expected: rev, Action: string(action), Proof: code,
		})
	}
	if code, ok := httpapi.PGErrorCode(err); ok && (code == "P0421" || code == "40001" || code == "BS002") {
		httpapi.WriteError(w, 409)
		return
	}
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == 0:
		httpapi.WriteError(w, 404)
	case next == -2:
		httpapi.WriteError(w, 422)
	case next == -3:
		httpapi.WriteError(w, 402)
	case next < 0:
		httpapi.WriteError(w, 409)
	default:
		httpapi.WriteJSON(w, 200, httpapi.DeliveryResult{Revision: strconv.FormatInt(next, 10)})
	}
}

func (a Fulfillment) GetCaptainAvailability(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.subject(w, r)
	if !ok {
		return
	}
	row, err := a.queries.CaptainAvailability(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	switch {
	case errors.Is(err, pgx.ErrNoRows):
		httpapi.WriteError(w, 404)
	case err != nil:
		httpapi.WriteError(w, 503)
	default:
		httpapi.WriteJSON(w, 200, httpapi.CaptainAvailability{Revision: strconv.FormatInt(row.AvailabilityRevision, 10), RemainingSeconds: row.RemainingSeconds, Service: httpapi.CaptainAvailabilityService(row.Service), RequestedService: httpapi.CaptainAvailabilityRequestedService(row.RequestedService)})
	}
}

func decodeAvailability(body io.Reader) (int64, int32, bool) {
	fields, valid := httpapi.DecodeObjectFields(body, 4096, "minutes", "revision")
	raw, _ := fields["revision"].(string)
	revision, err := strconv.ParseInt(raw, 10, 64)
	minutes, ok := httpapi.ParseStrictInt32(fields["minutes"], 0, 1440)
	return revision, minutes, valid && ok && err == nil && revision > 0 && strconv.FormatInt(revision, 10) == raw
}

func (a Fulfillment) SetCaptainAvailability(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.subject(w, r)
	if !ok {
		return
	}
	expected, minutes, valid := decodeAvailability(r.Body)
	if !httpapi.ValidJSONContentType(r) || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	next, err := a.queries.SetCaptainAvailability(r.Context(), fulfillmentqueries.SetCaptainAvailabilityParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Expected: expected, DurationMinutes: minutes,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case next == 0:
		httpapi.WriteError(w, 404)
	case next < 0:
		httpapi.WriteError(w, 409)
	default:
		httpapi.WriteJSON(w, 200, httpapi.DeliveryResult{Revision: strconv.FormatInt(next, 10)})
	}
}
