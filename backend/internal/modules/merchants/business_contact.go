package merchants

import (
	"encoding/json"
	"net/http"
	"regexp"
	"strconv"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var businessNumber = regexp.MustCompile(`^[+][1-9][0-9]{7,14}$`)
var businessContactFields = []string{"storeId", "revision", "contactOnly", "phone", "whatsapp"}
var publicBusinessContactFields = []string{"contactOnly", "phone", "whatsapp"}
var nullableBusinessContactFields = map[string]bool{"phone": true, "whatsapp": true}

type storeBusinessContact struct {
	StoreID     int64   `json:"storeId"`
	Revision    string  `json:"revision"`
	ContactOnly bool    `json:"contactOnly"`
	Phone       *string `json:"phone"`
	Whatsapp    *string `json:"whatsapp"`
}
type publicStoreBusinessContact struct {
	ContactOnly bool    `json:"contactOnly"`
	Phone       *string `json:"phone"`
	Whatsapp    *string `json:"whatsapp"`
}

func validBusinessNumber(v *string) bool { return v == nil || businessNumber.MatchString(*v) }
func businessContactRevision(s string) (int64, bool) {
	n, ok := httpapi.ParseStrictInt64(json.Number(s), 0, 9007199254740991)
	return n, ok && strconv.FormatInt(n, 10) == s
}
func validBusinessContact(v storeBusinessContact, id int64) bool {
	_, ok := businessContactRevision(v.Revision)
	return ok && v.StoreID == id && validBusinessNumber(v.Phone) && validBusinessNumber(v.Whatsapp)
}
func writeStoreBusinessContact(w http.ResponseWriter, raw []byte, err error, id int64) {
	writeThresholdResult(w, raw, err, businessContactFields, nullableBusinessContactFields,
		func(v storeBusinessContact) bool { return validBusinessContact(v, id) })
}
func (a Merchants) GetStoreBusinessContact(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.branchSubject(w, r, id)
	if !ok {
		return
	}
	if len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OwnerStoreBusinessContact(r.Context(), queries.OwnerStoreBusinessContactParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id})
	writeStoreBusinessContact(w, raw, err, id)
}
func (a Merchants) SaveStoreBusinessContact(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.branchSubject(w, r, id)
	if !ok {
		return
	}
	if len(r.URL.Query()) != 0 || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeNullableObjectFields(r.Body, 2048, []string{"phone", "whatsapp"},
		"requestId", "revision", "contactOnly", "phone", "whatsapp")
	key, keyOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	revision, _ := fields["revision"].(string)
	expected, revOK := businessContactRevision(revision)
	only, onlyOK := fields["contactOnly"].(bool)
	var phone, whatsapp pgtype.Text
	for name, dest := range map[string]*pgtype.Text{"phone": &phone, "whatsapp": &whatsapp} {
		if fields[name] == nil {
			continue
		}
		value, valid := fields[name].(string)
		if !valid || !businessNumber.MatchString(value) {
			httpapi.WriteError(w, 400)
			return
		}
		*dest = pgtype.Text{String: value, Valid: true}
	}
	if !ok || !keyOK || !revOK || expected >= 9007199254740991 || !onlyOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SaveStoreBusinessContact(r.Context(), queries.SaveStoreBusinessContactParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, RequestKey: pgtype.UUID{Bytes: key, Valid: true},
		Expected: expected, ContactOnly: only, Phone: phone, Whatsapp: whatsapp})
	value, status := decodeThresholdResponse(raw, err, businessContactFields, nullableBusinessContactFields,
		func(v storeBusinessContact) bool { return validBusinessContact(v, id) })
	if status != 200 {
		httpapi.WriteError(w, status)
		return
	}
	rev, _ := businessContactRevision(value.Revision)
	sameText := func(value *string, requested pgtype.Text) bool {
		return value == nil && !requested.Valid || value != nil && requested.Valid && *value == requested.String
	}
	if rev != expected+1 || value.ContactOnly != only || !sameText(value.Phone, phone) || !sameText(value.Whatsapp, whatsapp) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, value)
}
func (a Merchants) GetPublicStoreBusinessContact(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublicStoreBusinessContact(r.Context(), id)
	if err == nil && (len(raw) == 0 || string(raw) == "null") {
		httpapi.WriteError(w, 404)
		return
	}
	writeThresholdResult(w, raw, err, publicBusinessContactFields, nullableBusinessContactFields,
		func(v publicStoreBusinessContact) bool {
			return validBusinessNumber(v.Phone) && validBusinessNumber(v.Whatsapp)
		})
}
