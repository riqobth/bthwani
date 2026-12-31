package classifieds

import (
	"encoding/json"
	"net/http"
	"regexp"
	"strconv"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/classifieds/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var classifiedRevision = regexp.MustCompile(`^[1-9][0-9]{0,18}$`)

func classifiedSubject(subject uuid.UUID) pgtype.UUID {
	return pgtype.UUID{Bytes: [16]byte(subject), Valid: true}
}

func classifiedCommand(command uuid.UUID) pgtype.UUID {
	return pgtype.UUID{Bytes: [16]byte(command), Valid: command != uuid.Nil}
}

func parseClassifiedRevision(value string) (int64, bool) {
	if !classifiedRevision.MatchString(value) {
		return 0, false
	}
	parsed, err := strconv.ParseInt(value, 10, 64)
	return parsed, err == nil && parsed > 0
}

func writeClassifiedResult(w http.ResponseWriter, raw []byte, err error, successStatus int) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "", "null":
		httpapi.WriteError(w, 403)
	case "400":
		httpapi.WriteError(w, 400)
	case "404":
		httpapi.WriteError(w, 404)
	case "409":
		httpapi.WriteError(w, 409)
	default:
		if !json.Valid(raw) {
			httpapi.WriteError(w, 503)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(successStatus)
		_, _ = w.Write(raw)
	}
}

func decodeClassifiedBody(w http.ResponseWriter, r *http.Request, limit int, target any) bool {
	if !httpapi.DecodeJSONBody(r, limit, target) {
		httpapi.WriteError(w, 400)
		return false
	}
	return true
}

func marshalClassifiedBody(w http.ResponseWriter, body any) ([]byte, bool) {
	raw, err := json.Marshal(body)
	if err != nil {
		httpapi.WriteError(w, 400)
		return nil, false
	}
	return raw, true
}

func safeOffset(after *int) int32 {
	if after == nil || *after < 0 {
		return 0
	}
	if *after > 1000000 {
		return 1000000
	}
	return int32(*after)
}

func (a Classifieds) ListClassifiedCategories(w http.ResponseWriter, r *http.Request) {
	raw, err := a.queries.PublicCategories(r.Context())
	writeClassifiedResult(w, raw, err, http.StatusOK)
}

func (a Classifieds) ListPublicClassifiedListings(w http.ResponseWriter, r *http.Request, params httpapi.ListPublicClassifiedListingsParams) {
	arg := queries.PublicListingPageParams{AfterOffset: safeOffset(params.After)}
	if params.CategoryId != nil {
		if !httpapi.ValidSafeID(*params.CategoryId) {
			httpapi.WriteError(w, 400)
			return
		}
		arg.CategoryID = pgtype.Int8{Int64: *params.CategoryId, Valid: true}
	}
	if params.CityId != nil {
		if !httpapi.ValidSafeID(*params.CityId) {
			httpapi.WriteError(w, 400)
			return
		}
		arg.CityID = pgtype.Int8{Int64: *params.CityId, Valid: true}
	}
	if params.Q != nil {
		q := strings.TrimSpace(*params.Q)
		if len([]rune(q)) > 80 {
			httpapi.WriteError(w, 400)
			return
		}
		if q != "" {
			arg.QueryText = pgtype.Text{String: q, Valid: true}
		}
	}
	if params.MinPrice != nil {
		if *params.MinPrice < 0 || *params.MinPrice > 9007199254740991 {
			httpapi.WriteError(w, 400)
			return
		}
		arg.MinPrice = pgtype.Int8{Int64: *params.MinPrice, Valid: true}
	}
	if params.MaxPrice != nil {
		if *params.MaxPrice < 0 || *params.MaxPrice > 9007199254740991 {
			httpapi.WriteError(w, 400)
			return
		}
		arg.MaxPrice = pgtype.Int8{Int64: *params.MaxPrice, Valid: true}
	}
	if params.Currency != nil {
		if !httpapi.ValidCurrencyCodeSyntax(*params.Currency) {
			httpapi.WriteError(w, 400)
			return
		}
		arg.Currency = pgtype.Text{String: *params.Currency, Valid: true}
	}
	raw, err := a.queries.PublicListingPage(r.Context(), arg)
	writeClassifiedResult(w, raw, err, http.StatusOK)
}

func (a Classifieds) GetPublicClassifiedListing(w http.ResponseWriter, r *http.Request, id int64) {
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublicListingDetail(r.Context(), id)
	writeClassifiedResult(w, raw, err, http.StatusOK)
}

func (a Classifieds) RevealClassifiedListingContact(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.ClassifiedContactRequest
	if !decodeClassifiedBody(w, r, 1024, &body) {
		return
	}
	raw, err := a.queries.RevealListingContact(r.Context(), queries.RevealListingContactParams{
		Subject:  classifiedSubject(subject),
		TargetID: id,
		Method:   string(body.Method),
	})
	writeClassifiedResult(w, raw, err, http.StatusOK)
}

func (a Classifieds) ReportClassifiedListing(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.ClassifiedReportRequest
	if !decodeClassifiedBody(w, r, 4096, &body) {
		return
	}
	payload, ok := marshalClassifiedBody(w, map[string]any{
		"reason":  string(body.Reason),
		"details": strings.TrimSpace(body.Details),
	})
	if !ok {
		return
	}
	raw, err := a.queries.CreateReport(r.Context(), queries.CreateReportParams{
		Subject:   classifiedSubject(subject),
		CommandID: classifiedCommand(body.CommandId),
		TargetID:  id,
		Body:      payload,
	})
	writeClassifiedResult(w, raw, err, http.StatusCreated)
}

func (a Classifieds) ListMyClassifiedListings(w http.ResponseWriter, r *http.Request, params httpapi.ListMyClassifiedListingsParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.MyListingPage(r.Context(), queries.MyListingPageParams{
		Subject:     classifiedSubject(subject),
		AfterOffset: safeOffset(params.After),
	})
	writeClassifiedResult(w, raw, err, http.StatusOK)
}

func saveListingPayload(body httpapi.ClassifiedSaveRequest) map[string]any {
	img := ""
	if body.ImageUrl != nil {
		img = strings.TrimSpace(*body.ImageUrl)
	}
	m := map[string]any{
		"categoryId":    body.CategoryId,
		"cityId":        body.CityId,
		"title":         strings.TrimSpace(body.Title),
		"description":   body.Description,
		"currency":      strings.ToUpper(strings.TrimSpace(body.Currency)),
		"condition":     string(body.Condition),
		"imageUrl":      img,
		"contactPhone":  strings.TrimSpace(body.ContactPhone),
		"allowPhone":    body.AllowPhone,
		"allowSms":      body.AllowSms,
		"allowWhatsapp": body.AllowWhatsapp,
		"submit":        body.Submit,
	}
	if body.PriceMinor != nil {
		m["priceMinor"] = *body.PriceMinor
	}
	return m
}

func (a Classifieds) CreateMyClassifiedListing(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var body httpapi.ClassifiedSaveRequest
	if !decodeClassifiedBody(w, r, 16384, &body) {
		return
	}
	payload, ok := marshalClassifiedBody(w, saveListingPayload(body))
	if !ok {
		return
	}
	raw, err := a.queries.SaveListing(r.Context(), queries.SaveListingParams{
		Subject:   classifiedSubject(subject),
		CommandID: classifiedCommand(body.CommandId),
		Body:      payload,
	})
	writeClassifiedResult(w, raw, err, http.StatusCreated)
}

func (a Classifieds) UpdateMyClassifiedListing(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.ClassifiedSaveRequest
	if !decodeClassifiedBody(w, r, 16384, &body) {
		return
	}
	if body.ExpectedRevision == nil {
		httpapi.WriteError(w, 400)
		return
	}
	rev, ok := parseClassifiedRevision(*body.ExpectedRevision)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	payload, ok := marshalClassifiedBody(w, saveListingPayload(body))
	if !ok {
		return
	}
	raw, err := a.queries.SaveListing(r.Context(), queries.SaveListingParams{
		Subject:          classifiedSubject(subject),
		CommandID:        classifiedCommand(body.CommandId),
		TargetID:         pgtype.Int8{Int64: id, Valid: true},
		ExpectedRevision: pgtype.Int8{Int64: rev, Valid: true},
		Body:             payload,
	})
	writeClassifiedResult(w, raw, err, http.StatusOK)
}

func (a Classifieds) TransitionMyClassifiedListing(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.ClassifiedTransitionRequest
	if !decodeClassifiedBody(w, r, 2048, &body) {
		return
	}
	rev, ok := parseClassifiedRevision(body.ExpectedRevision)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.TransitionListing(r.Context(), queries.TransitionListingParams{
		Subject:          classifiedSubject(subject),
		CommandID:        classifiedCommand(body.CommandId),
		TargetID:         id,
		ExpectedRevision: rev,
		Action:           string(body.Action),
	})
	writeClassifiedResult(w, raw, err, http.StatusOK)
}

func (a Classifieds) ListOperatorClassifiedListings(w http.ResponseWriter, r *http.Request, params httpapi.ListOperatorClassifiedListingsParams) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	arg := queries.OperatorListingPageParams{AfterOffset: safeOffset(params.After)}
	if params.State != nil {
		s := strings.TrimSpace(*params.State)
		if s != "" {
			arg.FilterState = pgtype.Text{String: s, Valid: true}
		}
	}
	raw, err := a.queries.OperatorListingPage(r.Context(), arg)
	writeClassifiedResult(w, raw, err, http.StatusOK)
}

func (a Classifieds) DecideOperatorClassifiedListing(w http.ResponseWriter, r *http.Request, id int64) {
	actor, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.ClassifiedOperatorDecisionRequest
	if !decodeClassifiedBody(w, r, 4096, &body) {
		return
	}
	rev, ok := parseClassifiedRevision(body.ExpectedRevision)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	payload, ok := marshalClassifiedBody(w, map[string]any{
		"decision": string(body.Decision),
		"note":     strings.TrimSpace(body.Note),
	})
	if !ok {
		return
	}
	raw, err := a.queries.OperatorDecideListing(r.Context(), queries.OperatorDecideListingParams{
		Actor:            classifiedSubject(actor),
		CommandID:        classifiedCommand(body.CommandId),
		TargetID:         id,
		ExpectedRevision: rev,
		Body:             payload,
	})
	writeClassifiedResult(w, raw, err, http.StatusOK)
}

func (a Classifieds) ListOperatorClassifiedReports(w http.ResponseWriter, r *http.Request, params httpapi.ListOperatorClassifiedReportsParams) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	arg := queries.OperatorReportPageParams{AfterOffset: safeOffset(params.After)}
	if params.State != nil {
		s := strings.TrimSpace(*params.State)
		if s != "" {
			arg.FilterState = pgtype.Text{String: s, Valid: true}
		}
	}
	raw, err := a.queries.OperatorReportPage(r.Context(), arg)
	writeClassifiedResult(w, raw, err, http.StatusOK)
}

func (a Classifieds) ResolveOperatorClassifiedReport(w http.ResponseWriter, r *http.Request, id int64) {
	actor, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.ClassifiedOperatorResolveReportRequest
	if !decodeClassifiedBody(w, r, 4096, &body) {
		return
	}
	payload, ok := marshalClassifiedBody(w, map[string]any{
		"resolution": string(body.Resolution),
		"note":       strings.TrimSpace(body.Note),
	})
	if !ok {
		return
	}
	raw, err := a.queries.OperatorResolveReport(r.Context(), queries.OperatorResolveReportParams{
		Actor:     classifiedSubject(actor),
		CommandID: classifiedCommand(body.CommandId),
		ReportID:  id,
		Body:      payload,
	})
	writeClassifiedResult(w, raw, err, http.StatusOK)
}
