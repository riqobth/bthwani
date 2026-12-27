package commerce

import (
	"encoding/json"
	"errors"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func boolRequested(value *bool) bool { return value != nil && *value }
func reviewRequested(review, returns *bool) bool {
	return boolRequested(review) || boolRequested(returns)
}

func validReturnCondition(value string) bool {
	switch value {
	case "damaged", "different_item", "apparently_intact", "inconclusive":
		return true
	}
	return false
}

func validReturnInspection(row httpapi.ReturnInspection, orderID int64) bool {
	return row.OrderId == orderID && httpapi.ValidSafeID(row.ItemId) && row.Quantity > 0 && row.Quantity <= 10000 &&
		!row.ReceivedAt.IsZero() && (row.Condition == nil) == (row.InspectedAt == nil) &&
		(row.Condition == nil || validReturnCondition(string(*row.Condition)) && !row.InspectedAt.Before(row.ReceivedAt))
}

func attachReturnInspections(order *httpapi.Order, raw []byte) error {
	if len(raw) == 0 || string(raw) == "null" {
		return nil
	}
	var rows []httpapi.ReturnInspection
	if json.Unmarshal(raw, &rows) != nil || len(rows) < 1 || len(rows) > 50 || order.AfterDeliveryReview == nil || order.AfterDeliveryReview.AcknowledgedAt == nil ||
		string(order.AfterDeliveryReview.Reason) == "missing_item" {
		return errors.New("invalid return inspection projection")
	}
	sold := make(map[int64]int32, len(order.Items))
	for _, line := range order.Items {
		sold[line.ItemId] = line.Quantity
	}
	for _, row := range rows {
		if !validReturnInspection(row, order.Id) || row.Quantity > sold[row.ItemId] ||
			row.ReceivedAt.Before(*order.AfterDeliveryReview.AcknowledgedAt) {
			return errors.New("invalid returned order line")
		}
		delete(sold, row.ItemId)
	}
	order.ReturnedItems = &rows
	return nil
}

func (a Commerce) RecordReturnInspection(w http.ResponseWriter, r *http.Request, id, orderId, itemId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(orderId) || !httpapi.ValidSafeID(itemId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 1024, []string{"action"}, []string{"quantity", "condition", "measurement"})
	action, _ := fields["action"].(string)
	var units pgtype.Int4
	var condition pgtype.Text
	var measurement *httpapi.MeasuredReturnReceiptInput
	if value, present := fields["measurement"]; present {
		m, valid := value.(map[string]any)
		kind, kindOK := m["kind"].(string)
		base, baseOK := httpapi.ParseStrictInt32(m["receivedBase"], 1, 2147483647)
		if !valid || len(m) != 2 || !kindOK || (kind != "mass" && kind != "volume" && kind != "length") || !baseOK {
			httpapi.WriteError(w, 400)
			return
		}
		measurement = &httpapi.MeasuredReturnReceiptInput{Kind: httpapi.MeasurementKind(kind), ReceivedBase: base}
	}
	switch action {
	case "receive":
		if !ok || len(fields) != 2 {
			httpapi.WriteError(w, 400)
			return
		}
		if measurement == nil {
			q, valid := httpapi.ParseStrictInt32(fields["quantity"], 1, 10000)
			if !valid {
				httpapi.WriteError(w, 400)
				return
			}
			units = pgtype.Int4{Int32: q, Valid: true}
		}
	case "inspect":
		v, valid := fields["condition"].(string)
		expected := 2
		if measurement != nil {
			expected++
		}
		if !ok || !valid || !validReturnCondition(v) || len(fields) != expected {
			httpapi.WriteError(w, 400)
			return
		}
		condition = pgtype.Text{String: v, Valid: true}
	default:
		httpapi.WriteError(w, 400)
		return
	}
	var raw []byte
	var err error
	if measurement != nil {
		raw, err = a.queries.RecordMeasuredReturnInspection(r.Context(), commercequeries.RecordMeasuredReturnInspectionParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, TargetOrder: orderId, TargetItem: itemId,
			Kind: string(measurement.Kind), ReceivedBase: measurement.ReceivedBase, Action: action, Condition: condition,
		})
	} else {
		raw, err = a.queries.RecordReturnInspection(r.Context(), commercequeries.RecordReturnInspectionParams{
			Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, TargetOrder: orderId, TargetItem: itemId,
			Action: action, Units: units, Condition: condition,
		})
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var row httpapi.ReturnInspection
	if json.Unmarshal(raw, &row) != nil || !validReturnInspection(row, orderId) || row.ItemId != itemId ||
		(units.Valid && row.Quantity != units.Int32) || (measurement != nil && row.Quantity != 1) || (condition.Valid && (row.Condition == nil || string(*row.Condition) != condition.String)) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, row)
}
