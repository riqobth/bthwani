package commerce

import (
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeDeliveryCoordination(body io.Reader) (map[string]any, bool) {
	return httpapi.DecodeObjectFieldsWithOptionalNullable(body, 4096,
		[]string{"requestId", "expectedRevision", "proposalId", "confirmed"},
		[]string{"note"}, []string{"note"})
}

const (
	maxRescheduleMinor = int64(9007199254740991)
	nilUUIDString      = "00000000-0000-0000-0000-000000000000"
)

func validRescheduleText(s string) bool {
	return utf8.ValidString(s) && utf8.RuneCountInString(s) >= 1 && utf8.RuneCountInString(s) <= 240 &&
		strings.TrimSpace(s) == s && !strings.ContainsFunc(s, unicode.IsControl)
}

func parseRescheduleTimestamp(v any) (time.Time, bool) {
	s, ok := v.(string)
	if !ok || s == "" {
		return time.Time{}, false
	}
	t, err := time.Parse(time.RFC3339Nano, s)
	return t, err == nil
}

func parseSignedMinor(v any) (int64, bool) {
	num, ok := v.(json.Number)
	if ok {
		n, err := num.Int64()
		return n, err == nil && n >= -maxRescheduleMinor && n <= maxRescheduleMinor
	}
	f, ok := v.(float64)
	if !ok || f != float64(int64(f)) {
		return 0, false
	}
	n := int64(f)
	return n, n >= -maxRescheduleMinor && n <= maxRescheduleMinor
}

func writeDeliveryReschedule(w http.ResponseWriter, raw []byte, err error, order int64, allowNull bool) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		if httpapi.PGCode(err) == "BS002" {
			httpapi.WriteError(w, 409)
			return
		}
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
	case "null":
		if allowNull {
			httpapi.WriteJSON(w, 200, nil)
			return
		}
	}
	_, ok := itemRemovalFields(
		raw,
		"proposalId", "orderId", "expectedRevision",
		"originalWindowStart", "originalWindowEnd",
		"proposedWindowStart", "proposedWindowEnd",
		"feeDeltaMinor", "currency", "reason",
		"requiresDeliveryCoordination", "deliveryCoordinated",
		"coordinationNote", "rejectionPath", "resultRevision", "state",
	)
	if !ok {
		httpapi.WriteError(w, 503)
		return
	}
	var p httpapi.OrderDeliveryReschedule
	if json.Unmarshal(raw, &p) != nil || p.OrderId != order ||
		p.ProposalId.String() == nilUUIDString ||
		!validRescheduleText(p.Reason) ||
		!p.ProposedWindowEnd.After(p.ProposedWindowStart) ||
		(p.OriginalWindowStart == nil) != (p.OriginalWindowEnd == nil) ||
		p.FeeDeltaMinor < -maxRescheduleMinor || p.FeeDeltaMinor > maxRescheduleMinor ||
		len(p.Currency) != 3 || p.Currency != strings.ToUpper(p.Currency) {
		httpapi.WriteError(w, 503)
		return
	}
	for _, c := range p.Currency {
		if c < 'A' || c > 'Z' {
			httpapi.WriteError(w, 503)
			return
		}
	}
	if p.CoordinationNote != nil && !validRescheduleText(*p.CoordinationNote) {
		httpapi.WriteError(w, 503)
		return
	}
	rev, valid := itemRemovalRevision(p.ExpectedRevision)
	if !valid || (p.State != "pending" && p.State != "stale" && p.State != "accepted" && p.State != "rejected") {
		httpapi.WriteError(w, 503)
		return
	}
	if p.State == "accepted" || p.State == "rejected" {
		if p.ResultRevision == nil {
			httpapi.WriteError(w, 503)
			return
		}
		result, resValid := itemRemovalRevision(*p.ResultRevision)
		if !resValid || (p.State == "accepted" && (rev == 9223372036854775807 || result != rev+1)) ||
			(p.State == "rejected" && (result != rev || p.RejectionPath == nil)) {
			httpapi.WriteError(w, 503)
			return
		}
	} else if p.ResultRevision != nil || p.RejectionPath != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if p.State == "rejected" && *p.RejectionPath != "cancellation_policy" && *p.RejectionPath != "support_review" {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, p)
}

func (a Commerce) readDeliveryReschedule(w http.ResponseWriter, r *http.Request, order int64, store *int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(order) || (store != nil && !httpapi.ValidSafeID(*store)) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	var targetStore pgtype.Int8
	if store != nil {
		targetStore = pgtype.Int8{Int64: *store, Valid: true}
	}
	raw, err := a.queries.ReadOrderDeliveryReschedule(r.Context(), queries.ReadOrderDeliveryRescheduleParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: order, TargetStore: targetStore,
	})
	writeDeliveryReschedule(w, raw, err, order, true)
}

func (a Commerce) ReadCustomerOrderDeliveryReschedule(w http.ResponseWriter, r *http.Request, id int64) {
	a.readDeliveryReschedule(w, r, id, nil)
}

func (a Commerce) ReadMerchantOrderDeliveryReschedule(w http.ResponseWriter, r *http.Request, id, orderId int64) {
	a.readDeliveryReschedule(w, r, orderId, &id)
}

func (a Commerce) ProposeMerchantOrderDeliveryReschedule(w http.ResponseWriter, r *http.Request, id, orderId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(orderId) || r.Body == nil ||
		!httpapi.ValidJSONContentType(r) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 8192,
		"requestId", "expectedRevision", "proposedWindowStart", "proposedWindowEnd", "feeDeltaMinor", "reason")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	key, kOK := httpapi.ParseCanonicalUUID(f["requestId"])
	rev, rOK := itemRemovalRevision(f["expectedRevision"])
	start, sOK := parseRescheduleTimestamp(f["proposedWindowStart"])
	end, eOK := parseRescheduleTimestamp(f["proposedWindowEnd"])
	feeDelta, fOK := parseSignedMinor(f["feeDeltaMinor"])
	reason, reasonOK := f["reason"].(string)
	if !kOK || !rOK || !sOK || !eOK || !end.After(start) || !fOK || !reasonOK || !validRescheduleText(reason) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ProposeOrderDeliveryReschedule(r.Context(), queries.ProposeOrderDeliveryRescheduleParams{
		Subject:       pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore:   id,
		Target:        orderId,
		Expected:      rev,
		RequestKey:    pgtype.UUID{Bytes: key, Valid: true},
		ProposedStart: pgtype.Timestamptz{Time: start, Valid: true},
		ProposedEnd:   pgtype.Timestamptz{Time: end, Valid: true},
		FeeDeltaMinor: feeDelta,
		Reason:        reason,
	})
	writeDeliveryReschedule(w, raw, err, orderId, false)
}

func (a Commerce) CoordinateOrderDeliveryReschedule(w http.ResponseWriter, r *http.Request, id, orderId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(orderId) || r.Body == nil ||
		!httpapi.ValidJSONContentType(r) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := decodeDeliveryCoordination(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	key, kOK := httpapi.ParseCanonicalUUID(f["requestId"])
	proposal, pOK := httpapi.ParseCanonicalUUID(f["proposalId"])
	rev, rOK := itemRemovalRevision(f["expectedRevision"])
	confirmed, cOK := f["confirmed"].(bool)
	if !kOK || !pOK || !rOK || !cOK {
		httpapi.WriteError(w, 400)
		return
	}
	var note pgtype.Text
	if rawNote, exists := f["note"]; exists && rawNote != nil {
		s, ok := rawNote.(string)
		if !ok || !validRescheduleText(s) {
			httpapi.WriteError(w, 400)
			return
		}
		note = pgtype.Text{String: s, Valid: true}
	}
	raw, err := a.queries.CoordinateOrderDeliveryReschedule(r.Context(), queries.CoordinateOrderDeliveryRescheduleParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		Target:      orderId,
		TargetStore: pgtype.Int8{Int64: id, Valid: true},
		Proposal:    pgtype.UUID{Bytes: proposal, Valid: true},
		Expected:    rev,
		RequestKey:  pgtype.UUID{Bytes: key, Valid: true},
		Confirmed:   confirmed,
		Note:        note,
	})
	writeDeliveryReschedule(w, raw, err, orderId, false)
}

func (a Commerce) DecideCustomerOrderDeliveryReschedule(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || r.Body == nil || !httpapi.ValidJSONContentType(r) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "expectedRevision", "proposalId", "accept", "acceptFeeDelta")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	key, kOK := httpapi.ParseCanonicalUUID(f["requestId"])
	proposal, pOK := httpapi.ParseCanonicalUUID(f["proposalId"])
	rev, rOK := itemRemovalRevision(f["expectedRevision"])
	accept, aOK := f["accept"].(bool)
	acceptFee, afOK := f["acceptFeeDelta"].(bool)
	if !kOK || !pOK || !rOK || !aOK || !afOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.DecideOrderDeliveryReschedule(r.Context(), queries.DecideOrderDeliveryRescheduleParams{
		Subject:        pgtype.UUID{Bytes: subject, Valid: true},
		Target:         id,
		Proposal:       pgtype.UUID{Bytes: proposal, Valid: true},
		Expected:       rev,
		RequestKey:     pgtype.UUID{Bytes: key, Valid: true},
		Accept:         accept,
		AcceptFeeDelta: acceptFee,
	})
	writeDeliveryReschedule(w, raw, err, id, false)
}
