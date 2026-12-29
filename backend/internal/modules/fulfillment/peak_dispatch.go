package fulfillment

import (
	"encoding/json"
	"net/http"
	"strconv"
	"strings"
	"unicode"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validPeakReason(raw string) (string, bool) {
	trimmed := strings.TrimSpace(raw)
	if len([]rune(trimmed)) < 3 || len([]rune(trimmed)) > 300 {
		return "", false
	}
	for _, r := range trimmed {
		if unicode.IsControl(r) {
			return "", false
		}
	}
	return trimmed, true
}

func writePeakDispatchResult[T any](w http.ResponseWriter, raw []byte, err error, validate func(T) bool) {
	if code, ok := httpapi.PGErrorCode(err); ok && code == "BS002" {
		httpapi.WriteError(w, 409)
		return
	}
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var status int
	if json.Unmarshal(raw, &status) == nil {
		switch status {
		case 400, 403, 404, 409, 422:
			httpapi.WriteError(w, status)
			return
		}
		httpapi.WriteError(w, 503)
		return
	}
	var payload T
	if json.Unmarshal(raw, &payload) != nil || !validate(payload) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, payload)
}

func validPositiveRevision(raw string) bool {
	rev, err := strconv.ParseInt(raw, 10, 64)
	return err == nil && rev >= 1 && strconv.FormatInt(rev, 10) == raw
}

func validPeakCandidates(v httpapi.OperatorPeakDispatchCandidates) bool {
	if !httpapi.ValidSafeID(v.OrderId) || !validPositiveRevision(v.Revision) || v.MaxPeakActive < 1 || v.MaxPeakActive > 3 {
		return false
	}
	if v.DeliverySource != httpapi.OperatorPeakDispatchCandidatesDeliverySourceBthwani &&
		v.DeliverySource != httpapi.OperatorPeakDispatchCandidatesDeliverySourceStore {
		return false
	}
	for _, c := range v.Candidates {
		if !httpapi.ValidSafeID(c.CaptainId) || c.ActiveDeliveries < 0 || c.ActiveDeliveries > 3 || c.PeakCap < 1 || c.PeakCap > 3 || c.AvailableSeconds < 0 {
			return false
		}
	}
	return true
}

func validPeakAssignResult(v httpapi.OperatorPeakAssignResult) bool {
	return httpapi.ValidSafeID(v.OrderId) &&
		validPositiveRevision(v.Revision) &&
		httpapi.ValidSafeID(v.CaptainId) &&
		v.PeakOverride &&
		v.ActiveDeliveries >= 1 && v.ActiveDeliveries <= 3 &&
		(v.Stage == httpapi.OperatorPeakAssignResultStageAssigned ||
			v.Stage == httpapi.OperatorPeakAssignResultStageAuthorized ||
			v.Stage == httpapi.OperatorPeakAssignResultStagePickedUp ||
			v.Stage == httpapi.OperatorPeakAssignResultStageDelivered)
}

func (a Fulfillment) ListOperatorPeakDispatchCandidates(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ListOperatorPeakDispatchCandidates(r.Context(), queries.ListOperatorPeakDispatchCandidatesParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		TargetOrder: id,
	})
	writePeakDispatchResult(w, raw, err, validPeakCandidates)
}

func (a Fulfillment) AssignOperatorPeakDelivery(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 4096, "captainId", "revision", "reason")
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	captainID, okCaptain := httpapi.ParseStrictInt64(fields["captainId"], 1, 9007199254740991)
	rawRev, okRevStr := fields["revision"].(string)
	rev, errRev := strconv.ParseInt(rawRev, 10, 64)
	rawReason, okReasonStr := fields["reason"].(string)
	reason, okReason := validPeakReason(rawReason)
	if !okCaptain || !okRevStr || errRev != nil || rev < 1 || strconv.FormatInt(rev, 10) != rawRev || !okReasonStr || !okReason {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.AssignOperatorPeakDelivery(r.Context(), queries.AssignOperatorPeakDeliveryParams{
		Subject:       pgtype.UUID{Bytes: subject, Valid: true},
		TargetOrder:   id,
		Expected:      rev,
		TargetCaptain: captainID,
		Reason:        reason,
	})
	writePeakDispatchResult(w, raw, err, validPeakAssignResult)
}
