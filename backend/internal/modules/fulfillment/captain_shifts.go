package fulfillment

import (
	"encoding/json"
	"net/http"
	"strings"
	"time"
	"unicode"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validShiftNote(raw string) (string, bool) {
	trimmed := strings.TrimSpace(raw)
	if len([]rune(trimmed)) > 240 {
		return "", false
	}
	for _, r := range trimmed {
		if unicode.IsControl(r) {
			return "", false
		}
	}
	return trimmed, true
}

func validShiftWindow(startsAt, endsAt time.Time) bool {
	dur := endsAt.Sub(startsAt)
	return dur > 0 && dur <= 16*time.Hour
}

func writeShiftResult[T any](w http.ResponseWriter, raw []byte, err error) {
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

func (a Fulfillment) ListCaptainShifts(w http.ResponseWriter, r *http.Request, params httpapi.ListCaptainShiftsParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	limit := int32(30)
	if params.Limit != nil {
		if *params.Limit < 1 || *params.Limit > 100 {
			httpapi.WriteError(w, 400)
			return
		}
		limit = int32(*params.Limit)
	}
	var capID pgtype.Int8
	if params.CaptainId != nil {
		if !httpapi.ValidSafeID(*params.CaptainId) {
			httpapi.WriteError(w, 400)
			return
		}
		capID = pgtype.Int8{Int64: *params.CaptainId, Valid: true}
	}
	raw, err := a.queries.ListCaptainShifts(r.Context(), queries.ListCaptainShiftsParams{
		Subject:    pgtype.UUID{Bytes: subject, Valid: true},
		CaptainID:  capID,
		LimitCount: limit,
	})
	writeShiftResult[[]httpapi.CaptainShift](w, raw, err)
}

func (a Fulfillment) ScheduleCaptainShift(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(r.Body, 1024, []string{"captainId", "startsAt", "endsAt"}, []string{"note"})
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	capID, okCap := httpapi.ParseStrictInt64(fields["captainId"], 1, 9_000_000_000_000_000)
	if !okCap {
		httpapi.WriteError(w, 400)
		return
	}
	startStr, okS := fields["startsAt"].(string)
	endStr, okE := fields["endsAt"].(string)
	if !okS || !okE {
		httpapi.WriteError(w, 400)
		return
	}
	startsAt, errS := time.Parse(time.RFC3339, startStr)
	endsAt, errE := time.Parse(time.RFC3339, endStr)
	if errS != nil || errE != nil || !validShiftWindow(startsAt, endsAt) {
		httpapi.WriteError(w, 400)
		return
	}
	var note pgtype.Text
	if rawNote, exists := fields["note"]; exists {
		s, isStr := rawNote.(string)
		if !isStr {
			httpapi.WriteError(w, 400)
			return
		}
		norm, okN := validShiftNote(s)
		if !okN {
			httpapi.WriteError(w, 400)
			return
		}
		if norm != "" {
			note = pgtype.Text{String: norm, Valid: true}
		}
	}
	raw, err := a.queries.ScheduleCaptainShift(r.Context(), queries.ScheduleCaptainShiftParams{
		Subject:   pgtype.UUID{Bytes: subject, Valid: true},
		CaptainID: capID,
		StartsAt:  pgtype.Timestamptz{Time: startsAt.UTC(), Valid: true},
		EndsAt:    pgtype.Timestamptz{Time: endsAt.UTC(), Valid: true},
		Note:      note,
	})
	writeShiftResult[httpapi.CaptainShift](w, raw, err)
}

func (a Fulfillment) ListMyCaptainShifts(w http.ResponseWriter, r *http.Request, params httpapi.ListMyCaptainShiftsParams) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	limit := int32(20)
	if params.Limit != nil {
		if *params.Limit < 1 || *params.Limit > 100 {
			httpapi.WriteError(w, 400)
			return
		}
		limit = int32(*params.Limit)
	}
	raw, err := a.queries.ListMyCaptainShifts(r.Context(), queries.ListMyCaptainShiftsParams{
		Subject:    pgtype.UUID{Bytes: subject, Valid: true},
		LimitCount: limit,
	})
	writeShiftResult[[]httpapi.CaptainShift](w, raw, err)
}

func (a Fulfillment) TransitionCaptainShift(w http.ResponseWriter, r *http.Request, shiftId int64) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(shiftId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 512, "expectedRevision", "action")
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	rev, okRev := httpapi.ParseStrictInt32(fields["expectedRevision"], 1, 1_000_000_000)
	action, okAct := fields["action"].(string)
	if !okRev || !okAct || (action != "start" && action != "complete" && action != "cancel") {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.TransitionCaptainShift(r.Context(), queries.TransitionCaptainShiftParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		ShiftID:          shiftId,
		ExpectedRevision: rev,
		Action:           action,
	})
	writeShiftResult[httpapi.CaptainShift](w, raw, err)
}
