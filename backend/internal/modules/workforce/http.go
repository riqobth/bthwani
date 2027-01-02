package workforce

import (
	"encoding/json"
	"net/http"
	"regexp"
	"strconv"
	"strings"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/workforce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var revisionRe = regexp.MustCompile(`^[1-9][0-9]{0,18}$`)

func toPGUUID(id uuid.UUID) pgtype.UUID {
	return pgtype.UUID{Bytes: [16]byte(id), Valid: id != uuid.Nil}
}

func parseRevision(value string) (int64, bool) {
	if !revisionRe.MatchString(value) {
		return 0, false
	}
	parsed, err := strconv.ParseInt(value, 10, 64)
	return parsed, err == nil && parsed > 0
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

func writeResult(w http.ResponseWriter, raw []byte, err error, successStatus int) {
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

func decodeBody(w http.ResponseWriter, r *http.Request, limit int, target any) bool {
	if !httpapi.DecodeJSONBody(r, limit, target) {
		httpapi.WriteError(w, 400)
		return false
	}
	return true
}

func marshalPayload(w http.ResponseWriter, body any) ([]byte, bool) {
	raw, err := json.Marshal(body)
	if err != nil {
		httpapi.WriteError(w, 400)
		return nil, false
	}
	return raw, true
}

func employeeBodyMap(req httpapi.WorkforceSaveEmployeeRequest) map[string]any {
	docs := make([]httpapi.WorkforceDocumentRef, 0)
	if req.Documents != nil {
		docs = *req.Documents
	}
	status := "active"
	if req.EmploymentStatus != nil {
		status = string(*req.EmploymentStatus)
	}
	dept := ""
	if req.Department != nil {
		dept = strings.TrimSpace(*req.Department)
	}
	phone := ""
	if req.Phone != nil {
		phone = strings.TrimSpace(*req.Phone)
	}
	notes := ""
	if req.Notes != nil {
		notes = *req.Notes
	}
	return map[string]any{
		"fullName":         strings.TrimSpace(req.FullName),
		"jobTitle":         strings.TrimSpace(req.JobTitle),
		"department":       dept,
		"phone":            phone,
		"employmentStatus": status,
		"startDate":        strings.TrimSpace(req.StartDate),
		"notes":            notes,
		"documents":        docs,
	}
}

func shiftBodyMap(req httpapi.WorkforceSaveShiftRequest) map[string]any {
	label := ""
	if req.Label != nil {
		label = strings.TrimSpace(*req.Label)
	}
	active := true
	if req.Active != nil {
		active = *req.Active
	}
	return map[string]any{
		"dayOfWeek": req.DayOfWeek,
		"startTime": strings.TrimSpace(req.StartTime),
		"endTime":   strings.TrimSpace(req.EndTime),
		"label":     label,
		"active":    active,
	}
}

func optTextStatus(v *httpapi.ListCompanyEmployeesParamsStatus) pgtype.Text {
	if v == nil || *v == "" {
		return pgtype.Text{}
	}
	return pgtype.Text{String: string(*v), Valid: true}
}

func optTextStoreStatus(v *httpapi.ListStoreEmployeesParamsStatus) pgtype.Text {
	if v == nil || *v == "" {
		return pgtype.Text{}
	}
	return pgtype.Text{String: string(*v), Valid: true}
}

func optQuery(v *string) pgtype.Text {
	if v == nil {
		return pgtype.Text{}
	}
	q := strings.TrimSpace(*v)
	if q == "" {
		return pgtype.Text{}
	}
	return pgtype.Text{String: q, Valid: true}
}

// --- Company endpoints (Operator only) ---

func (a Workforce) ListCompanyEmployees(w http.ResponseWriter, r *http.Request, params httpapi.ListCompanyEmployeesParams) {
	if _, ok := a.requireOperatorPermission(w, r, "company_workforce:read"); !ok {
		return
	}
	raw, err := a.queries.CompanyEmployeePage(r.Context(), queries.CompanyEmployeePageParams{
		FilterStatus: optTextStatus(params.Status),
		QueryText:    optQuery(params.Q),
		AfterOffset:  safeOffset(params.After),
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Workforce) GetCompanyEmployee(w http.ResponseWriter, r *http.Request, id int64) {
	if _, ok := a.requireOperatorPermission(w, r, "company_workforce:read"); !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CompanyEmployeeDetail(r.Context(), id)
	writeResult(w, raw, err, http.StatusOK)
}

func (a Workforce) CreateCompanyEmployee(w http.ResponseWriter, r *http.Request) {
	actor, ok := a.requireOperatorPermission(w, r, "company_workforce:write")
	if !ok {
		return
	}
	var req httpapi.WorkforceSaveEmployeeRequest
	if !decodeBody(w, r, 16384, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, employeeBodyMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.CompanySaveEmployee(r.Context(), queries.CompanySaveEmployeeParams{
		Actor:     toPGUUID(actor),
		CommandID: toPGUUID(req.CommandId),
		Body:      body,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

func (a Workforce) UpdateCompanyEmployee(w http.ResponseWriter, r *http.Request, id int64) {
	actor, ok := a.requireOperatorPermission(w, r, "company_workforce:write")
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.WorkforceSaveEmployeeRequest
	if !decodeBody(w, r, 16384, &req) {
		return
	}
	if req.CommandId == uuid.Nil || req.ExpectedRevision == nil {
		httpapi.WriteError(w, 400)
		return
	}
	rev, ok := parseRevision(*req.ExpectedRevision)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, employeeBodyMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.CompanySaveEmployee(r.Context(), queries.CompanySaveEmployeeParams{
		Actor:            toPGUUID(actor),
		CommandID:        toPGUUID(req.CommandId),
		TargetID:         pgtype.Int8{Int64: id, Valid: true},
		ExpectedRevision: pgtype.Int8{Int64: rev, Valid: true},
		Body:             body,
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Workforce) EndCompanyEmployee(w http.ResponseWriter, r *http.Request, id int64) {
	actor, ok := a.requireOperatorPermission(w, r, "company_workforce:write")
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.WorkforceEndEmployeeRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	rev, ok := parseRevision(req.ExpectedRevision)
	if !ok || req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	reason := ""
	if req.Reason != nil {
		reason = strings.TrimSpace(*req.Reason)
	}
	raw, err := a.queries.CompanyEndEmployee(r.Context(), queries.CompanyEndEmployeeParams{
		Actor:            toPGUUID(actor),
		CommandID:        toPGUUID(req.CommandId),
		TargetID:         id,
		ExpectedRevision: rev,
		EndDateText:      strings.TrimSpace(req.EndDate),
		ReasonText:       reason,
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Workforce) CreateCompanyEmployeeShift(w http.ResponseWriter, r *http.Request, id int64) {
	actor, ok := a.requireOperatorPermission(w, r, "company_workforce:write")
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.WorkforceSaveShiftRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, shiftBodyMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.CompanySaveShift(r.Context(), queries.CompanySaveShiftParams{
		Actor:          toPGUUID(actor),
		CommandID:      toPGUUID(req.CommandId),
		TargetEmployee: id,
		Body:           body,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

func (a Workforce) UpdateCompanyEmployeeShift(w http.ResponseWriter, r *http.Request, id int64, shiftId int64) {
	actor, ok := a.requireOperatorPermission(w, r, "company_workforce:write")
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(shiftId) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.WorkforceSaveShiftRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil || req.ExpectedRevision == nil {
		httpapi.WriteError(w, 400)
		return
	}
	rev, ok := parseRevision(*req.ExpectedRevision)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, shiftBodyMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.CompanySaveShift(r.Context(), queries.CompanySaveShiftParams{
		Actor:            toPGUUID(actor),
		CommandID:        toPGUUID(req.CommandId),
		TargetEmployee:   id,
		ShiftID:          pgtype.Int8{Int64: shiftId, Valid: true},
		ExpectedRevision: pgtype.Int8{Int64: rev, Valid: true},
		Body:             body,
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Workforce) DeleteCompanyEmployeeShift(w http.ResponseWriter, r *http.Request, id int64, shiftId int64) {
	actor, ok := a.requireOperatorPermission(w, r, "company_workforce:write")
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(shiftId) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.WorkforceDeleteShiftRequest
	if !decodeBody(w, r, 1024, &req) {
		return
	}
	rev, ok := parseRevision(req.ExpectedRevision)
	if !ok || req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CompanyDeleteShift(r.Context(), queries.CompanyDeleteShiftParams{
		Actor:            toPGUUID(actor),
		CommandID:        toPGUUID(req.CommandId),
		TargetEmployee:   id,
		ShiftID:          shiftId,
		ExpectedRevision: rev,
	})
	writeResult(w, raw, err, http.StatusOK)
}

// --- Store endpoints (Owner or authorized store manager) ---

func (a Workforce) ListStoreEmployees(w http.ResponseWriter, r *http.Request, storeId int64, params httpapi.ListStoreEmployeesParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(storeId) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreEmployeePage(r.Context(), queries.StoreEmployeePageParams{
		Subject:      toPGUUID(subject),
		TargetStore:  storeId,
		FilterStatus: optTextStoreStatus(params.Status),
		QueryText:    optQuery(params.Q),
		AfterOffset:  safeOffset(params.After),
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Workforce) GetStoreEmployee(w http.ResponseWriter, r *http.Request, storeId int64, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(storeId) || !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreEmployeeDetail(r.Context(), queries.StoreEmployeeDetailParams{
		Subject:     toPGUUID(subject),
		TargetStore: storeId,
		TargetID:    id,
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Workforce) CreateStoreEmployee(w http.ResponseWriter, r *http.Request, storeId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(storeId) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.WorkforceSaveEmployeeRequest
	if !decodeBody(w, r, 16384, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, employeeBodyMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.StoreSaveEmployee(r.Context(), queries.StoreSaveEmployeeParams{
		Subject:     toPGUUID(subject),
		TargetStore: storeId,
		CommandID:   toPGUUID(req.CommandId),
		Body:        body,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

func (a Workforce) UpdateStoreEmployee(w http.ResponseWriter, r *http.Request, storeId int64, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(storeId) || !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.WorkforceSaveEmployeeRequest
	if !decodeBody(w, r, 16384, &req) {
		return
	}
	if req.CommandId == uuid.Nil || req.ExpectedRevision == nil {
		httpapi.WriteError(w, 400)
		return
	}
	rev, ok := parseRevision(*req.ExpectedRevision)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, employeeBodyMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.StoreSaveEmployee(r.Context(), queries.StoreSaveEmployeeParams{
		Subject:          toPGUUID(subject),
		TargetStore:      storeId,
		CommandID:        toPGUUID(req.CommandId),
		TargetID:         pgtype.Int8{Int64: id, Valid: true},
		ExpectedRevision: pgtype.Int8{Int64: rev, Valid: true},
		Body:             body,
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Workforce) EndStoreEmployee(w http.ResponseWriter, r *http.Request, storeId int64, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(storeId) || !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.WorkforceEndEmployeeRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	rev, ok := parseRevision(req.ExpectedRevision)
	if !ok || req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	reason := ""
	if req.Reason != nil {
		reason = strings.TrimSpace(*req.Reason)
	}
	raw, err := a.queries.StoreEndEmployee(r.Context(), queries.StoreEndEmployeeParams{
		Subject:          toPGUUID(subject),
		TargetStore:      storeId,
		CommandID:        toPGUUID(req.CommandId),
		TargetID:         id,
		ExpectedRevision: rev,
		EndDateText:      strings.TrimSpace(req.EndDate),
		ReasonText:       reason,
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Workforce) CreateStoreEmployeeShift(w http.ResponseWriter, r *http.Request, storeId int64, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(storeId) || !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.WorkforceSaveShiftRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, shiftBodyMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.StoreSaveShift(r.Context(), queries.StoreSaveShiftParams{
		Subject:        toPGUUID(subject),
		TargetStore:    storeId,
		CommandID:      toPGUUID(req.CommandId),
		TargetEmployee: id,
		Body:           body,
	})
	writeResult(w, raw, err, http.StatusCreated)
}

func (a Workforce) UpdateStoreEmployeeShift(w http.ResponseWriter, r *http.Request, storeId int64, id int64, shiftId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(storeId) || !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(shiftId) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.WorkforceSaveShiftRequest
	if !decodeBody(w, r, 4096, &req) {
		return
	}
	if req.CommandId == uuid.Nil || req.ExpectedRevision == nil {
		httpapi.WriteError(w, 400)
		return
	}
	rev, ok := parseRevision(*req.ExpectedRevision)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	body, ok := marshalPayload(w, shiftBodyMap(req))
	if !ok {
		return
	}
	raw, err := a.queries.StoreSaveShift(r.Context(), queries.StoreSaveShiftParams{
		Subject:          toPGUUID(subject),
		TargetStore:      storeId,
		CommandID:        toPGUUID(req.CommandId),
		TargetEmployee:   id,
		ShiftID:          pgtype.Int8{Int64: shiftId, Valid: true},
		ExpectedRevision: pgtype.Int8{Int64: rev, Valid: true},
		Body:             body,
	})
	writeResult(w, raw, err, http.StatusOK)
}

func (a Workforce) DeleteStoreEmployeeShift(w http.ResponseWriter, r *http.Request, storeId int64, id int64, shiftId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(storeId) || !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(shiftId) {
		httpapi.WriteError(w, 400)
		return
	}
	var req httpapi.WorkforceDeleteShiftRequest
	if !decodeBody(w, r, 1024, &req) {
		return
	}
	rev, ok := parseRevision(req.ExpectedRevision)
	if !ok || req.CommandId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreDeleteShift(r.Context(), queries.StoreDeleteShiftParams{
		Subject:          toPGUUID(subject),
		TargetStore:      storeId,
		CommandID:        toPGUUID(req.CommandId),
		TargetEmployee:   id,
		ShiftID:          shiftId,
		ExpectedRevision: rev,
	})
	writeResult(w, raw, err, http.StatusOK)
}
