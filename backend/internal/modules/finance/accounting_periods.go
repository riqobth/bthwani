package finance

import (
	"encoding/json"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var accountingPeriodKeyPattern = regexp.MustCompile(`^[0-9]{4}-(0[1-9]|1[0-2])$`)

func validFinanceDecimalID(s string) bool {
	n, err := strconv.ParseInt(s, 10, 64)
	return err == nil && n > 0 && strconv.FormatInt(n, 10) == s
}

func validAccountingPeriod(p httpapi.AccountingPeriod) bool {
	return httpapi.ValidSafeID(p.Id) &&
		accountingPeriodKeyPattern.MatchString(p.PeriodKey) &&
		!p.StartsAt.IsZero() && p.EndsAt.After(p.StartsAt) &&
		p.Status == httpapi.AccountingPeriodStatusClosed &&
		validFinanceDecimalID(p.LockedBy) && !p.LockedAt.IsZero() &&
		p.LockNote != "" && httpapi.ValidTextField(p.LockNote, 240) && strings.TrimSpace(p.LockNote) == p.LockNote &&
		p.RequestId != uuid.Nil
}

func validPeriodAdjustment(a httpapi.PeriodAdjustment) bool {
	return httpapi.ValidSafeID(a.Id) && a.RequestId != uuid.Nil &&
		httpapi.ValidSafeID(a.EntryId) && httpapi.ValidSafeID(a.OriginalEntryId) &&
		httpapi.ValidSafeID(a.ClosedPeriodId) && httpapi.ValidSafeID(a.DebitAccountId) &&
		httpapi.ValidSafeID(a.CreditAccountId) && a.DebitAccountId != a.CreditAccountId &&
		httpapi.ValidSafeID(a.AmountMinor) && len(a.Currency) == 3 &&
		a.Reason != "" && httpapi.ValidTextField(a.Reason, 240) && strings.TrimSpace(a.Reason) == a.Reason &&
		validFinanceDecimalID(a.PostedBy) && !a.PostedAt.IsZero()
}

func writeFinancePeriodStatus(w http.ResponseWriter, raw []byte, err error) bool {
	if err != nil {
		httpapi.WriteError(w, 503)
		return false
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return false
	case "403":
		httpapi.WriteError(w, 403)
		return false
	case "404":
		httpapi.WriteError(w, 404)
		return false
	case "409":
		httpapi.WriteError(w, 409)
		return false
	}
	return true
}

func (a Finance) ListOperatorAccountingPeriods(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.ListAccountingPeriods(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if !writeFinancePeriodStatus(w, raw, err) {
		return
	}
	var out []httpapi.AccountingPeriod
	if json.Unmarshal(raw, &out) != nil || out == nil {
		httpapi.WriteError(w, 503)
		return
	}
	for _, p := range out {
		if !validAccountingPeriod(p) {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Finance) LockOperatorAccountingPeriod(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "periodKey", "startsAt", "endsAt", "lockNote")
	reqID, reqOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	periodKey, keyOK := fields["periodKey"].(string)
	startsStr, startsOK := fields["startsAt"].(string)
	endsStr, endsOK := fields["endsAt"].(string)
	note, noteOK := fields["lockNote"].(string)
	if !ok || !reqOK || !keyOK || !startsOK || !endsOK || !noteOK ||
		!accountingPeriodKeyPattern.MatchString(periodKey) ||
		note == "" || !httpapi.ValidTextField(note, 240) || strings.TrimSpace(note) != note {
		httpapi.WriteError(w, 400)
		return
	}
	startsAt, err1 := time.Parse(time.RFC3339Nano, startsStr)
	endsAt, err2 := time.Parse(time.RFC3339Nano, endsStr)
	if err1 != nil || err2 != nil || !endsAt.After(startsAt) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.LockAccountingPeriod(r.Context(), financequeries.LockAccountingPeriodParams{
		Subject:    pgtype.UUID{Bytes: subject, Valid: true},
		RequestKey: pgtype.UUID{Bytes: reqID, Valid: true},
		PeriodKey:  periodKey,
		StartsAt:   pgtype.Timestamptz{Time: startsAt, Valid: true},
		EndsAt:     pgtype.Timestamptz{Time: endsAt, Valid: true},
		LockNote:   note,
	})
	if !writeFinancePeriodStatus(w, raw, err) {
		return
	}
	var out httpapi.AccountingPeriod
	if json.Unmarshal(raw, &out) != nil || !validAccountingPeriod(out) || out.RequestId != reqID {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 201, out)
}

func (a Finance) ListOperatorPeriodAdjustments(w http.ResponseWriter, r *http.Request, params httpapi.ListOperatorPeriodAdjustmentsParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	var before pgtype.Int8
	if params.Before != nil {
		if !httpapi.ValidSafeID(*params.Before) {
			httpapi.WriteError(w, 400)
			return
		}
		before = pgtype.Int8{Int64: *params.Before, Valid: true}
	}
	raw, err := a.queries.ListPeriodAdjustments(r.Context(), financequeries.ListPeriodAdjustmentsParams{
		Subject:  pgtype.UUID{Bytes: subject, Valid: true},
		BeforeID: before,
	})
	if !writeFinancePeriodStatus(w, raw, err) {
		return
	}
	var out []httpapi.PeriodAdjustment
	if json.Unmarshal(raw, &out) != nil || out == nil || len(out) > 100 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, adj := range out {
		if !validPeriodAdjustment(adj) {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, out)
}

func (a Finance) PostOperatorPeriodAdjustment(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "originalEntryId", "debitAccountId", "creditAccountId", "amountMinor", "reason")
	reqID, reqOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	origID, origOK := httpapi.ParseStrictInt64(fields["originalEntryId"], 1, 9007199254740991)
	debitID, debitOK := httpapi.ParseStrictInt64(fields["debitAccountId"], 1, 9007199254740991)
	creditID, creditOK := httpapi.ParseStrictInt64(fields["creditAccountId"], 1, 9007199254740991)
	amount, amtOK := httpapi.ParseStrictInt64(fields["amountMinor"], 1, 9007199254740991)
	reason, reasonOK := fields["reason"].(string)
	if !ok || !reqOK || !origOK || !debitOK || !creditOK || !amtOK || !reasonOK ||
		debitID == creditID || reason == "" || !httpapi.ValidTextField(reason, 240) || strings.TrimSpace(reason) != reason {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PostPeriodAdjustment(r.Context(), financequeries.PostPeriodAdjustmentParams{
		Subject:       pgtype.UUID{Bytes: subject, Valid: true},
		RequestKey:    pgtype.UUID{Bytes: reqID, Valid: true},
		OriginalEntry: origID,
		DebitAcc:      debitID,
		CreditAcc:     creditID,
		Amount:        amount,
		Reason:        reason,
	})
	if !writeFinancePeriodStatus(w, raw, err) {
		return
	}
	var out httpapi.PeriodAdjustment
	if json.Unmarshal(raw, &out) != nil || !validPeriodAdjustment(out) || out.RequestId != reqID {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 201, out)
}
