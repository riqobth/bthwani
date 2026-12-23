package notifications

import (
	"encoding/json"
	"io"
	"net/http"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/notifications/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeAddressBell(body io.Reader) (httpapi.AddressArrivalBell, int64, bool) {
	var out httpapi.AddressArrivalBell
	fields, ok := httpapi.DecodeObjectFieldsWithOptionalNullable(body, 2048,
		[]string{"mode", "quietStartMinute", "quietEndMinute", "revision"}, nil, []string{"quietStartMinute", "quietEndMinute"})
	if !ok {
		return out, 0, false
	}
	mode, okMode := fields["mode"].(string)
	if !okMode || (mode != "sound" && mode != "vibrate" && mode != "silent") {
		return out, 0, false
	}
	revision, okRev := fields["revision"].(string)
	rev, err := strconv.ParseInt(revision, 10, 64)
	if !okRev || err != nil || rev < 0 || rev == 9223372036854775807 || strconv.FormatInt(rev, 10) != revision {
		return out, 0, false
	}
	if (fields["quietStartMinute"] == nil) != (fields["quietEndMinute"] == nil) {
		return out, 0, false
	}
	if fields["quietStartMinute"] != nil {
		start, okStart := httpapi.ParseStrictInt64(fields["quietStartMinute"], 0, 1439)
		end, okEnd := httpapi.ParseStrictInt64(fields["quietEndMinute"], 0, 1439)
		if !okStart || !okEnd || start == end {
			return out, 0, false
		}
		a, b := int(start), int(end)
		out.QuietStartMinute = &a
		out.QuietEndMinute = &b
	}
	out.Mode = httpapi.AddressArrivalBellMode(mode)
	out.Revision = revision
	return out, rev, true
}

func writeAddressBell(w http.ResponseWriter, raw []byte, err error) {
	w.Header().Set("Cache-Control", "no-store")
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	var status int
	if json.Unmarshal(raw, &status) == nil && (status == 400 || status == 404 || status == 409) {
		httpapi.WriteError(w, status)
		return
	}
	var result httpapi.AddressArrivalBell
	if json.Unmarshal(raw, &result) != nil || result.Revision == "" ||
		(result.Mode != "sound" && result.Mode != "vibrate" && result.Mode != "silent") {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}

func (a Notifications) GetCustomerAddressBell(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.CustomerAddressBell(r.Context(), queries.CustomerAddressBellParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id})
	writeAddressBell(w, raw, err)
}

func bellMinute(v *int) pgtype.Int4 {
	if v == nil {
		return pgtype.Int4{}
	}
	return pgtype.Int4{Int32: int32(*v), Valid: true}
}

func (a Notifications) UpdateCustomerAddressBell(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	input, rev, ok := decodeAddressBell(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SetCustomerAddressBell(r.Context(), queries.SetCustomerAddressBellParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, Expected: rev, Mode: string(input.Mode),
		QuietStart: bellMinute(input.QuietStartMinute), QuietEnd: bellMinute(input.QuietEndMinute)})
	writeAddressBell(w, raw, err)
}
