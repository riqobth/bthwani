package finance

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"
	"unicode"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var adenLocation = time.FixedZone("Asia/Aden", 3*3600)

func adenRunDate(now time.Time) time.Time {
	local := now.In(adenLocation)
	return time.Date(local.Year(), local.Month(), local.Day(), 0, 0, 0, 0, time.UTC)
}

func validReconciliationNote(raw string) (string, bool) {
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

func writeReconciliationResult[T any](w http.ResponseWriter, raw []byte, err error) {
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

// RunScheduledDailyReconciliation executes the idempotent read-only daily provider
// reconciliation run for the Asia/Aden calendar date without mutating any balance.
func RunScheduledDailyReconciliation(ctx context.Context, db *pgxpool.Pool, now time.Time) (httpapi.ProviderReconciliationRun, error) {
	var out httpapi.ProviderReconciliationRun
	raw, err := queries.New(db).RunProviderReconciliation(ctx, queries.RunProviderReconciliationParams{
		Subject:     pgtype.UUID{},
		RunDate:     pgtype.Date{Time: adenRunDate(now), Valid: true},
		Provider:    "all",
		TriggerKind: "scheduled_daily",
	})
	if err != nil {
		return out, err
	}
	if err := json.Unmarshal(raw, &out); err != nil {
		return out, err
	}
	if out.Id < 1 || out.RunDate != adenRunDate(now).Format("2006-01-02") ||
		out.Provider != httpapi.ProviderReconciliationRunProviderAll ||
		out.TriggerKind != httpapi.ScheduledDaily || !out.Status.Valid() {
		return out, errors.New("invalid scheduled reconciliation receipt")
	}
	return out, nil
}

func (a Finance) ListProviderReconciliationRuns(w http.ResponseWriter, r *http.Request, params httpapi.ListProviderReconciliationRunsParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	limit := int32(20)
	if params.Limit != nil {
		if *params.Limit < 1 || *params.Limit > 50 {
			httpapi.WriteError(w, 400)
			return
		}
		limit = int32(*params.Limit)
	}
	raw, err := a.queries.ListProviderReconciliationRuns(r.Context(), queries.ListProviderReconciliationRunsParams{
		Subject:    pgtype.UUID{Bytes: subject, Valid: true},
		LimitCount: limit,
	})
	writeReconciliationResult[[]httpapi.ProviderReconciliationRun](w, raw, err)
}

func (a Finance) RunProviderReconciliation(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(r.Body, 1024, []string{"provider"}, []string{"runDate"})
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	provider, okProv := fields["provider"].(string)
	if !okProv || (provider != "all" && provider != "synthetic-a" && provider != "synthetic-b") {
		httpapi.WriteError(w, 400)
		return
	}
	runDate := adenRunDate(time.Now())
	if rawDate, exists := fields["runDate"]; exists {
		s, isStr := rawDate.(string)
		if !isStr {
			httpapi.WriteError(w, 400)
			return
		}
		parsed, err := time.Parse("2006-01-02", s)
		if err != nil {
			httpapi.WriteError(w, 400)
			return
		}
		runDate = parsed
	}
	raw, err := a.queries.RunProviderReconciliation(r.Context(), queries.RunProviderReconciliationParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		RunDate:     pgtype.Date{Time: runDate, Valid: true},
		Provider:    provider,
		TriggerKind: "operator_manual",
	})
	writeReconciliationResult[httpapi.ProviderReconciliationRun](w, raw, err)
}

func (a Finance) AcknowledgeProviderReconciliationDiscrepancy(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 2048, "note")
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	rawNote, okStr := fields["note"].(string)
	note, okNote := validReconciliationNote(rawNote)
	if !okStr || !okNote {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.AcknowledgeProviderReconciliationDiscrepancy(r.Context(), queries.AcknowledgeProviderReconciliationDiscrepancyParams{
		Subject:  pgtype.UUID{Bytes: subject, Valid: true},
		TargetID: id,
		Note:     note,
	})
	writeReconciliationResult[httpapi.ProviderReconciliationDiscrepancy](w, raw, err)
}
