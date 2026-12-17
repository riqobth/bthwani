package finance

import (
	"encoding/json"
	"net/http"
	"regexp"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func returnPageCursor(r *http.Request, key string) (pgtype.Int8, bool) {
	query := r.URL.Query()
	values, present := query[key]
	if !present {
		return pgtype.Int8{}, true
	}
	if len(values) != 1 {
		return pgtype.Int8{}, false
	}
	id, err := strconv.ParseInt(values[0], 10, 64)
	if err != nil || !httpapi.ValidSafeID(id) || strconv.FormatInt(id, 10) != values[0] {
		return pgtype.Int8{}, false
	}
	return pgtype.Int8{Int64: id, Valid: true}, true
}

func (a Finance) ListReturnPaymentEvidence(w http.ResponseWriter, r *http.Request, params httpapi.ListReturnPaymentEvidenceParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	beforeOrder, orderOK := returnPageCursor(r, "beforeOrder")
	beforeItem, itemOK := returnPageCursor(r, "beforeItem")
	if !orderOK || !itemOK || beforeOrder.Valid != beforeItem.Valid || len(r.URL.Query()["includeAttestation"]) > 1 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadReturnPaymentEvidence(r.Context(), financequeries.ReadReturnPaymentEvidenceParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeOrder: beforeOrder, BeforeItem: beforeItem, IncludeAttestation: params.IncludeAttestation != nil && *params.IncludeAttestation,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "403":
		httpapi.WriteError(w, 403)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	}
	var page httpapi.ReturnPaymentEvidencePage
	if json.Unmarshal(raw, &page) != nil || page.Items == nil || len(page.Items) > 20 || (page.More && len(page.Items) != 20) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, page)
}

var returnEvidenceVersion = regexp.MustCompile("^[a-f0-9]{64}$")

func (a Finance) AttestReturnPaymentEvidence(w http.ResponseWriter, r *http.Request, id, itemId int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(itemId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStringFields(r.Body, 1024, "version")
	version := fields["version"]
	if !ok || !returnEvidenceVersion.MatchString(version) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.AttestReturnEvidence(r.Context(), financequeries.AttestReturnEvidenceParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: id, TargetItem: itemId, ExpectedVersion: version,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "403":
		httpapi.WriteError(w, 403)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var receipt httpapi.ReturnEvidenceAttestation
	if json.Unmarshal(raw, &receipt) != nil || receipt.Version != version || string(receipt.State) != "recorded" ||
		receipt.RecordedAt == nil || receipt.RecordedAt.IsZero() {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, receipt)
}
