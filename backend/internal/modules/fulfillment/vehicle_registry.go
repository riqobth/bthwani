package fulfillment

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"regexp"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var registryNamespace = regexp.MustCompile(`^[a-z][a-z0-9_]{0,79}$`)
var registryReference = regexp.MustCompile(`^[A-Z0-9]{1,160}$`)

// The registry is a provisional identity and preference service. Its review
// does not authorize a dispatch or release a safety hold.
func registryInput[T any](r *http.Request, required, optional []string) (T, bool) {
	var body T
	if r.Body == nil || !httpapi.ValidJSONContentType(r) {
		return body, false
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 8192, required, optional)
	if !ok {
		return body, false
	}
	key, ok := fields["requestId"].(string)
	if !ok {
		return body, false
	}
	_, validID := httpapi.ParseCanonicalUUID(key)
	if !validID {
		return body, false
	}
	raw, err := json.Marshal(fields)
	if err != nil || json.Unmarshal(raw, &body) != nil {
		return body, false
	}
	return body, true
}

func registryResult(w http.ResponseWriter, raw []byte, err error) bool {
	if err != nil {
		switch httpapi.PGCode(err) {
		case "22023", "22P02":
			httpapi.WriteError(w, 400)
		case "42501":
			httpapi.WriteError(w, 403)
		case "40001", "23505":
			httpapi.WriteError(w, 409)
		default:
			httpapi.WriteError(w, 503)
		}
		return false
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return false
	}
	return true
}

func registryObject(raw []byte, required []string, result any) bool {
	_, ok := httpapi.DecodeObjectFieldsWithOptionalNullable(bytes.NewReader(raw), len(raw),
		required, nil, []string{"reviewNote", "canonicalVehicleId", "vehicleId"})
	if !ok {
		return false
	}
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	return decoder.Decode(result) == nil && decoder.Decode(new(any)) == io.EOF
}

func registryVehicle(raw []byte, operator bool) (httpapi.RegisteredVehicle, bool) {
	var v httpapi.RegisteredVehicle
	keys := []string{"id", "captainPersonId", "revision", "identityRevision", "vehicleType",
		"plateNumber", "makeModel", "color", "verificationState", "reviewNote",
		"canonicalVehicleId", "createdAt", "updatedAt"}
	if !registryObject(raw, keys, &v) || !httpapi.ValidSafeID(v.Id) ||
		!httpapi.ValidSafeID(v.CaptainPersonId) || !httpapi.ValidSafeID(v.Revision) ||
		!httpapi.ValidSafeID(v.IdentityRevision) || v.IdentityRevision > v.Revision ||
		!v.VehicleType.Valid() || !v.VerificationState.Valid() || v.CreatedAt.IsZero() || v.UpdatedAt.IsZero() ||
		!registryFields(string(v.VehicleType), v.PlateNumber, v.MakeModel, v.Color) ||
		(v.ReviewNote != nil && (*v.ReviewNote == "" || !httpapi.ValidTextField(*v.ReviewNote, 240))) ||
		(string(v.VerificationState) == "pending" && v.ReviewNote != nil) ||
		((string(v.VerificationState) == "rejected" || string(v.VerificationState) == "duplicate") && v.ReviewNote == nil) {
		return v, false
	}
	if operator && string(v.VerificationState) == "duplicate" && v.CanonicalVehicleId == nil {
		return v, false
	}
	if v.CanonicalVehicleId != nil && (!operator || !httpapi.ValidSafeID(*v.CanonicalVehicleId) ||
		*v.CanonicalVehicleId == v.Id || string(v.VerificationState) != "duplicate") {
		return v, false
	}
	return v, true
}

func registryFields(t, plate, model, color string) bool {
	return (t == "bicycle" || t == "motorcycle" || t == "car" || t == "van") &&
		plate != "" && model != "" && color != "" &&
		httpapi.ValidTextField(plate, 32) && httpapi.ValidTextField(model, 80) && httpapi.ValidTextField(color, 40)
}

func registrySubject(subject uuid.UUID) pgtype.UUID {
	return pgtype.UUID{Bytes: subject, Valid: true}
}

func registryCursor(w http.ResponseWriter, before *int64) (pgtype.Int8, bool) {
	if before == nil {
		return pgtype.Int8{}, true
	}
	if !httpapi.ValidSafeID(*before) {
		httpapi.WriteError(w, 400)
		return pgtype.Int8{}, false
	}
	return pgtype.Int8{Int64: *before, Valid: true}, true
}

func registryPage(w http.ResponseWriter, raw []byte, operator bool, before *int64) {
	var page struct {
		Items     []json.RawMessage `json:"items"`
		More      bool              `json:"more"`
		Selection json.RawMessage   `json:"selection"`
	}
	keys := []string{"items", "more"}
	if !operator {
		keys = append(keys, "selection")
	}
	if !registryObject(raw, keys, &page) || page.Items == nil || len(page.Items) > 50 ||
		(page.More && len(page.Items) != 50) {
		httpapi.WriteError(w, 503)
		return
	}
	var previous, captain int64
	for _, item := range page.Items {
		v, ok := registryVehicle(item, operator)
		if !ok || (before != nil && v.Id >= *before) || (previous != 0 && v.Id >= previous) ||
			(!operator && captain != 0 && v.CaptainPersonId != captain) {
			httpapi.WriteError(w, 503)
			return
		}
		previous = v.Id
		captain = v.CaptainPersonId
	}
	if !operator {
		var selection httpapi.VehicleRegistrySelection
		if !registrySelection(page.Selection, &selection) {
			httpapi.WriteError(w, 503)
			return
		}
	}
	// The validated projection contains no private identity references.
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func registrySelection(raw []byte, result *httpapi.VehicleRegistrySelection) bool {
	return registryObject(raw, []string{"vehicleId", "revision"}, result) &&
		result.Revision >= 0 && result.Revision <= 9007199254740991 &&
		(result.VehicleId == nil || (httpapi.ValidSafeID(*result.VehicleId) && result.Revision > 0))
}

func (a Fulfillment) ListCaptainVehicleRegistry(w http.ResponseWriter, r *http.Request, p httpapi.ListCaptainVehicleRegistryParams) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	before, ok := registryCursor(w, p.Before)
	if !ok {
		return
	}
	raw, err := a.queries.ListRegisteredVehicles(r.Context(), queries.ListRegisteredVehiclesParams{
		Subject: registrySubject(subject), BeforeID: before,
	})
	if registryResult(w, raw, err) {
		registryPage(w, raw, false, p.Before)
	}
}

func (a Fulfillment) ListOperatorVehicleRegistry(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorVehicleRegistryParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	before, ok := registryCursor(w, p.Before)
	if !ok {
		return
	}
	raw, err := a.queries.ListVehicleRegistryReviews(r.Context(), queries.ListVehicleRegistryReviewsParams{
		Subject: registrySubject(subject), BeforeID: before,
	})
	if registryResult(w, raw, err) {
		registryPage(w, raw, true, p.Before)
	}
}

func (a Fulfillment) ListVehicleIdentityAuthorities(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.ListVehicleIdentityAuthorities(r.Context(), registrySubject(subject))
	if !registryResult(w, raw, err) {
		return
	}
	var rows []json.RawMessage
	if json.Unmarshal(raw, &rows) != nil || rows == nil {
		httpapi.WriteError(w, 503)
		return
	}
	seen := map[string]bool{}
	for _, row := range rows {
		var v httpapi.VehicleIdentityAuthority
		if !registryObject(row, []string{"namespace", "label"}, &v) ||
			!registryNamespace.MatchString(v.Namespace) || v.Label == "" || !httpapi.ValidTextField(v.Label, 120) || seen[v.Namespace] {
			httpapi.WriteError(w, 503)
			return
		}
		seen[v.Namespace] = true
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func writeRegistryVehicle(w http.ResponseWriter, raw []byte, err error, operator bool, check func(httpapi.RegisteredVehicle) bool) {
	if !registryResult(w, raw, err) {
		return
	}
	v, ok := registryVehicle(raw, operator)
	if !ok || !check(v) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, v)
}

func (a Fulfillment) RegisterCaptainVehicle(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	body, ok := registryInput[httpapi.RegisterVehicleInput](r, []string{"requestId", "vehicleType", "plateNumber", "makeModel", "color"}, nil)
	if !ok || !registryFields(string(body.VehicleType), body.PlateNumber, body.MakeModel, body.Color) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.RegisterVehicle(r.Context(), queries.RegisterVehicleParams{
		Subject: registrySubject(subject), RequestID: registrySubject(uuid.UUID(body.RequestId)),
		VehicleType: string(body.VehicleType), Plate: body.PlateNumber, Model: body.MakeModel, Color: body.Color,
	})
	writeRegistryVehicle(w, raw, err, false, func(v httpapi.RegisteredVehicle) bool {
		return v.Revision == 1 && v.IdentityRevision == 1 && string(v.VerificationState) == "pending" &&
			string(v.VehicleType) == string(body.VehicleType) && v.PlateNumber == body.PlateNumber &&
			v.MakeModel == body.MakeModel && v.Color == body.Color
	})
}

func (a Fulfillment) UpdateCaptainRegisteredVehicle(w http.ResponseWriter, r *http.Request, vehicleId int64) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	body, ok := registryInput[httpapi.UpdateRegisteredVehicleInput](r, []string{"requestId", "revision", "vehicleType", "plateNumber", "makeModel", "color"}, nil)
	if !ok || !httpapi.ValidSafeID(vehicleId) || !httpapi.ValidSafeID(body.Revision) ||
		body.Revision >= 9007199254740991 || !registryFields(string(body.VehicleType), body.PlateNumber, body.MakeModel, body.Color) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.UpdateRegisteredVehicle(r.Context(), queries.UpdateRegisteredVehicleParams{
		Subject: registrySubject(subject), RequestID: registrySubject(uuid.UUID(body.RequestId)), VehicleID: vehicleId,
		ExpectedRevision: body.Revision, VehicleType: string(body.VehicleType), Plate: body.PlateNumber, Model: body.MakeModel, Color: body.Color,
	})
	writeRegistryVehicle(w, raw, err, false, func(v httpapi.RegisteredVehicle) bool {
		return v.Id == vehicleId && v.Revision == body.Revision+1 && string(v.VehicleType) == string(body.VehicleType) &&
			v.PlateNumber == body.PlateNumber && v.MakeModel == body.MakeModel && v.Color == body.Color
	})
}

func (a Fulfillment) SelectCaptainRegisteredVehicle(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.linkedSubject(w, r)
	if !ok {
		return
	}
	body, ok := registryInput[httpapi.SelectRegisteredVehicleInput](r, []string{"requestId", "vehicleId", "selectionRevision"}, nil)
	if !ok || !httpapi.ValidSafeID(body.VehicleId) || body.SelectionRevision < 0 || body.SelectionRevision >= 9007199254740991 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SelectRegisteredVehicle(r.Context(), queries.SelectRegisteredVehicleParams{
		Subject: registrySubject(subject), RequestID: registrySubject(uuid.UUID(body.RequestId)),
		VehicleID: body.VehicleId, ExpectedSelectionRevision: body.SelectionRevision,
	})
	if !registryResult(w, raw, err) {
		return
	}
	var selection httpapi.VehicleRegistrySelection
	if !registrySelection(raw, &selection) || selection.VehicleId == nil || *selection.VehicleId != body.VehicleId ||
		selection.Revision != body.SelectionRevision+1 {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, selection)
}

func (a Fulfillment) ReviewRegisteredVehicle(w http.ResponseWriter, r *http.Request, vehicleId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	body, ok := registryInput[httpapi.ReviewRegisteredVehicleInput](r,
		[]string{"requestId", "revision", "decision", "note"}, []string{"identityNamespace", "identityReference", "canonicalVehicleId"})
	valid := ok && httpapi.ValidSafeID(vehicleId) && httpapi.ValidSafeID(body.Revision) &&
		body.Revision < 9007199254740991 && httpapi.ValidTextField(body.Note, 240)
	switch string(body.Decision) {
	case "verified":
		valid = valid && body.IdentityNamespace != nil && body.IdentityReference != nil &&
			registryNamespace.MatchString(*body.IdentityNamespace) && registryReference.MatchString(*body.IdentityReference) &&
			body.CanonicalVehicleId == nil
	case "rejected":
		valid = valid && body.Note != "" && body.IdentityNamespace == nil && body.IdentityReference == nil && body.CanonicalVehicleId == nil
	case "duplicate":
		valid = valid && body.Note != "" && body.CanonicalVehicleId != nil && httpapi.ValidSafeID(*body.CanonicalVehicleId) &&
			*body.CanonicalVehicleId != vehicleId && body.IdentityNamespace != nil && body.IdentityReference != nil &&
			registryNamespace.MatchString(*body.IdentityNamespace) && registryReference.MatchString(*body.IdentityReference)
	default:
		valid = false
	}
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	var namespace, reference pgtype.Text
	var canonical pgtype.Int8
	if body.IdentityNamespace != nil {
		namespace = pgtype.Text{String: *body.IdentityNamespace, Valid: true}
	}
	if body.IdentityReference != nil {
		reference = pgtype.Text{String: *body.IdentityReference, Valid: true}
	}
	if body.CanonicalVehicleId != nil {
		canonical = pgtype.Int8{Int64: *body.CanonicalVehicleId, Valid: true}
	}
	raw, err := a.queries.ReviewRegisteredVehicle(r.Context(), queries.ReviewRegisteredVehicleParams{
		Subject: registrySubject(subject), RequestID: registrySubject(uuid.UUID(body.RequestId)), VehicleID: vehicleId,
		ExpectedRevision: body.Revision, Decision: string(body.Decision), Note: body.Note,
		IdentityNamespace: namespace, IdentityReference: reference, CanonicalVehicleID: canonical,
	})
	writeRegistryVehicle(w, raw, err, true, func(v httpapi.RegisteredVehicle) bool {
		noteMatches := (body.Note == "" && v.ReviewNote == nil) ||
			(body.Note != "" && v.ReviewNote != nil && *v.ReviewNote == body.Note)
		return noteMatches && v.Id == vehicleId && v.Revision == body.Revision+1 && string(v.VerificationState) == string(body.Decision) &&
			((body.CanonicalVehicleId == nil && v.CanonicalVehicleId == nil) ||
				(body.CanonicalVehicleId != nil && v.CanonicalVehicleId != nil && *body.CanonicalVehicleId == *v.CanonicalVehicleId))
	})
}
