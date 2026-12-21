package logistics

import (
	"encoding/json"
	"net/http"
	"strings"
	"unicode"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/logistics/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validExceptionNote(note string) bool {
	if len([]rune(note)) > 240 {
		return false
	}
	for _, r := range note {
		if unicode.IsControl(r) {
			return false
		}
	}
	return true
}

func (a Logistics) ReportCaptainParcelException(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	var body httpapi.ReportCaptainParcelExceptionInput
	if !decodeParcelBody(w, r, &body) {
		return
	}
	note := ""
	if body.Note != nil {
		note = strings.TrimSpace(*body.Note)
	}
	if body.Revision < 1 || !body.Reason.Valid() || !validExceptionNote(note) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CaptainReportParcelException(r.Context(), queries.CaptainReportParcelExceptionParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		TargetID:         id,
		ExpectedRevision: body.Revision,
		Reason:           string(body.Reason),
		Note:             note,
	})
	if err != nil {
		switch parcelPgCode(err) {
		case "42501":
			httpapi.WriteError(w, 403)
		case "40001":
			httpapi.WriteError(w, 409)
		case "22023":
			httpapi.WriteError(w, 400)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var updated httpapi.ParcelRequest
	if json.Unmarshal(raw, &updated) != nil || updated.Id != id || updated.Status != "exception" || updated.Revision != body.Revision+1 {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, updated)
}
