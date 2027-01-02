package fulfillment

import (
	"encoding/json"
	"net/http"
	"strings"
	"unicode"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validJoinText(raw string, minLen, maxLen int) (string, bool) {
	trimmed := strings.TrimSpace(raw)
	n := len([]rune(trimmed))
	if n < minLen || n > maxLen {
		return "", false
	}
	for _, r := range trimmed {
		if unicode.IsControl(r) {
			return "", false
		}
	}
	return trimmed, true
}

func validJoinVehicleType(v string) bool {
	switch v {
	case "motorcycle", "car", "van", "bicycle", "other":
		return true
	default:
		return false
	}
}

func validJoinStatus(v string) bool {
	switch v {
	case "new", "contacted", "eligible_for_onboarding", "rejected", "archived":
		return true
	default:
		return false
	}
}

func validJoinChannel(v string) bool {
	switch v {
	case "phone", "whatsapp", "sms":
		return true
	default:
		return false
	}
}

func validJoinOutcome(v string) bool {
	switch v {
	case "answered", "no_answer", "invalid_number", "callback_requested":
		return true
	default:
		return false
	}
}

func validJoinDecision(v string) bool {
	switch v {
	case "eligible_for_onboarding", "rejected", "archived":
		return true
	default:
		return false
	}
}

func writeJoinResult[T any](w http.ResponseWriter, raw []byte, err error) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var status int
	if json.Unmarshal(raw, &status) == nil {
		switch status {
		case 400, 403, 404, 409:
			httpapi.WriteError(w, status)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	var payload T
	if json.Unmarshal(raw, &payload) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, payload)
}

func (a Fulfillment) SubmitCaptainJoinRequest(w http.ResponseWriter, r *http.Request) {
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(
		r.Body,
		2048,
		[]string{"requestId", "fullName", "phone", "city", "vehicleType", "purposeAcknowledged", "requestedService"},
		[]string{"experienceNote"},
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	reqID, okID := httpapi.ParseCanonicalUUID(fields["requestId"])
	if !okID {
		httpapi.WriteError(w, 400)
		return
	}
	rawName, okN := fields["fullName"].(string)
	name, validN := validJoinText(rawName, 2, 120)
	if !okN || !validN {
		httpapi.WriteError(w, 400)
		return
	}
	rawPhone, okP := fields["phone"].(string)
	phone, validP := validJoinText(rawPhone, 6, 32)
	if !okP || !validP {
		httpapi.WriteError(w, 400)
		return
	}
	rawCity, okC := fields["city"].(string)
	city, validC := validJoinText(rawCity, 2, 80)
	if !okC || !validC {
		httpapi.WriteError(w, 400)
		return
	}
	vehicleType, okV := fields["vehicleType"].(string)
	if !okV || !validJoinVehicleType(vehicleType) {
		httpapi.WriteError(w, 400)
		return
	}
	service, okService := fields["requestedService"].(string)
	if !okService || (service != "delivery" && service != "passenger") {
		httpapi.WriteError(w, 400)
		return
	}
	if service == "delivery" && vehicleType != "motorcycle" {
		httpapi.WriteError(w, 400)
		return
	}
	ack, okAck := fields["purposeAcknowledged"].(bool)
	if !okAck || !ack {
		httpapi.WriteError(w, 400)
		return
	}
	var note pgtype.Text
	if rawNote, exists := fields["experienceNote"]; exists && rawNote != nil {
		s, isStr := rawNote.(string)
		if !isStr {
			httpapi.WriteError(w, 400)
			return
		}
		trimmed, okNote := validJoinText(s, 0, 500)
		if !okNote {
			httpapi.WriteError(w, 400)
			return
		}
		if trimmed != "" {
			note = pgtype.Text{String: trimmed, Valid: true}
		}
	}
	raw, err := a.queries.SubmitCaptainJoinRequest(r.Context(), queries.SubmitCaptainJoinRequestParams{
		RequestID:           pgtype.UUID{Bytes: reqID, Valid: true},
		FullName:            name,
		Phone:               phone,
		City:                city,
		VehicleType:         vehicleType,
		ExperienceNote:      note,
		PurposeAcknowledged: true,
		Service:             service,
	})
	writeJoinResult[httpapi.CaptainJoinReceipt](w, raw, err)
}

func (a Fulfillment) ListCaptainJoinRequests(w http.ResponseWriter, r *http.Request, params httpapi.ListCaptainJoinRequestsParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	limit := int32(50)
	if params.Limit != nil {
		if *params.Limit < 1 || *params.Limit > 100 {
			httpapi.WriteError(w, 400)
			return
		}
		limit = int32(*params.Limit)
	}
	var status pgtype.Text
	if params.Status != nil {
		s := string(*params.Status)
		if !validJoinStatus(s) {
			httpapi.WriteError(w, 400)
			return
		}
		status = pgtype.Text{String: s, Valid: true}
	}
	raw, err := a.queries.ListCaptainJoinRequests(r.Context(), queries.ListCaptainJoinRequestsParams{
		Subject:    pgtype.UUID{Bytes: subject, Valid: true},
		Status:     status,
		LimitCount: limit,
	})
	writeJoinResult[[]httpapi.CaptainJoinRequest](w, raw, err)
}

func (a Fulfillment) RecordCaptainJoinContactAttempt(w http.ResponseWriter, r *http.Request, joinRequestId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(joinRequestId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(
		r.Body,
		1024,
		[]string{"expectedRevision", "channel", "outcome"},
		[]string{"note"},
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	rev, okRev := httpapi.ParseStrictInt32(fields["expectedRevision"], 1, 2_000_000_000)
	if !okRev {
		httpapi.WriteError(w, 400)
		return
	}
	channel, okCh := fields["channel"].(string)
	if !okCh || !validJoinChannel(channel) {
		httpapi.WriteError(w, 400)
		return
	}
	outcome, okOut := fields["outcome"].(string)
	if !okOut || !validJoinOutcome(outcome) {
		httpapi.WriteError(w, 400)
		return
	}
	var note pgtype.Text
	if rawNote, exists := fields["note"]; exists && rawNote != nil {
		s, isStr := rawNote.(string)
		if !isStr {
			httpapi.WriteError(w, 400)
			return
		}
		trimmed, okNote := validJoinText(s, 0, 300)
		if !okNote {
			httpapi.WriteError(w, 400)
			return
		}
		if trimmed != "" {
			note = pgtype.Text{String: trimmed, Valid: true}
		}
	}
	raw, err := a.queries.RecordCaptainJoinContactAttempt(r.Context(), queries.RecordCaptainJoinContactAttemptParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		JoinRequestID:    joinRequestId,
		ExpectedRevision: rev,
		Channel:          channel,
		Outcome:          outcome,
		Note:             note,
	})
	writeJoinResult[httpapi.CaptainJoinRequest](w, raw, err)
}

func (a Fulfillment) DecideCaptainJoinRequest(w http.ResponseWriter, r *http.Request, joinRequestId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(joinRequestId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(
		r.Body,
		1536,
		[]string{"expectedRevision", "decision"},
		[]string{"note"},
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	rev, okRev := httpapi.ParseStrictInt32(fields["expectedRevision"], 1, 2_000_000_000)
	if !okRev {
		httpapi.WriteError(w, 400)
		return
	}
	decision, okDec := fields["decision"].(string)
	if !okDec || !validJoinDecision(decision) {
		httpapi.WriteError(w, 400)
		return
	}
	var note pgtype.Text
	if rawNote, exists := fields["note"]; exists && rawNote != nil {
		s, isStr := rawNote.(string)
		if !isStr {
			httpapi.WriteError(w, 400)
			return
		}
		trimmed, okNote := validJoinText(s, 0, 500)
		if !okNote {
			httpapi.WriteError(w, 400)
			return
		}
		if trimmed != "" {
			note = pgtype.Text{String: trimmed, Valid: true}
		}
	}
	if decision == "rejected" && !note.Valid {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.DecideCaptainJoinRequest(r.Context(), queries.DecideCaptainJoinRequestParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		JoinRequestID:    joinRequestId,
		ExpectedRevision: rev,
		Decision:         decision,
		Note:             note,
	})
	writeJoinResult[httpapi.CaptainJoinRequest](w, raw, err)
}

func (a Fulfillment) RequestCaptainService(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.subject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 1024, "service")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, ok := fields["service"].(string)
	service := httpapi.CaptainServiceRequestService(raw)
	if !ok || !service.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	result, err := a.queries.RequestCaptainService(r.Context(), queries.RequestCaptainServiceParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Service: raw,
	})
	writeJoinResult[httpapi.CaptainServiceRequest](w, result, err)
}
