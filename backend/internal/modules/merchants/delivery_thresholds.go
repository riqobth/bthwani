package merchants

import (
	"bytes"
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	queries "github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const maxThresholdInteger int64 = 9007199254740991

func validThresholdCurrency(s string) bool {
	return len(s) == 3 && s[0] >= 'A' && s[0] <= 'Z' && s[1] >= 'A' && s[1] <= 'Z' && s[2] >= 'A' && s[2] <= 'Z'
}

func sameThresholdValue[T comparable](a, b *T) bool {
	return (a == nil && b == nil) || (a != nil && b != nil && *a == *b)
}

func validThresholdPolicy(p httpapi.DeliveryThresholdPolicy) bool {
	return p.Version >= 0 && p.Version <= maxThresholdInteger &&
		(p.Version != 0 || (!p.AllowStoreMinimum && !p.AllowStoreFreeThreshold))
}

func validStoreThresholds(p httpapi.StoreDeliveryThresholds, store int64) bool {
	if p.StoreId != store || p.Version < 0 || p.Version > maxThresholdInteger ||
		(p.Version > 0 && p.PlatformVersion == 0) ||
		!validThresholdPolicy(httpapi.DeliveryThresholdPolicy{Version: p.PlatformVersion,
			AllowStoreMinimum: p.AllowStoreMinimum, AllowStoreFreeThreshold: p.AllowStoreFreeThreshold}) {
		return false
	}
	if (p.MinimumMinor == nil && p.FreeThresholdMinor == nil) != (p.Currency == nil) ||
		(p.Currency != nil && !validThresholdCurrency(*p.Currency)) ||
		(p.Version == 0 && (p.Currency != nil || p.MinimumMinor != nil || p.FreeThresholdMinor != nil)) {
		return false
	}
	for _, value := range []*int64{p.MinimumMinor, p.FreeThresholdMinor, p.EffectiveMinimumMinor, p.EffectiveFreeThresholdMinor} {
		if value != nil && (*value < 0 || *value > maxThresholdInteger) {
			return false
		}
	}
	// A revoked permission stays ineffective until the Store confirms again,
	// even if the platform subsequently permits that setting.
	return (p.EffectiveMinimumMinor == nil ||
		(p.AllowStoreMinimum && sameThresholdValue(p.MinimumMinor, p.EffectiveMinimumMinor))) &&
		(p.EffectiveFreeThresholdMinor == nil ||
			(p.AllowStoreFreeThreshold && sameThresholdValue(p.FreeThresholdMinor, p.EffectiveFreeThresholdMinor)))
}

// Every field in the response is required, including the nullable values.
func decodeThresholdResponse[T any](raw []byte, err error, fields []string, nullable map[string]bool, valid func(T) bool) (T, int) {
	var value T
	if err != nil {
		return value, 503
	}
	switch string(raw) {
	case "400":
		return value, 400
	case "403":
		return value, 403
	case "404":
		return value, 404
	case "409":
		return value, 409
	}
	var members map[string]json.RawMessage
	if json.Unmarshal(raw, &members) != nil || len(members) != len(fields) {
		return value, 503
	}
	for _, field := range fields {
		member, ok := members[field]
		if !ok || (!nullable[field] && bytes.Equal(bytes.TrimSpace(member), []byte("null"))) {
			return value, 503
		}
	}
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&value) != nil || !valid(value) {
		return value, 503
	}
	return value, 200
}

var thresholdPolicyFields = []string{"version", "allowStoreMinimum", "allowStoreFreeThreshold"}
var storeThresholdFields = []string{"storeId", "version", "platformVersion", "allowStoreMinimum", "allowStoreFreeThreshold", "currency", "minimumMinor", "freeThresholdMinor", "effectiveMinimumMinor", "effectiveFreeThresholdMinor"}
var nullableThresholdFields = map[string]bool{"currency": true, "minimumMinor": true, "freeThresholdMinor": true, "effectiveMinimumMinor": true, "effectiveFreeThresholdMinor": true}

func writeThresholdResult[T any](w http.ResponseWriter, raw []byte, err error, fields []string, nullable map[string]bool, valid func(T) bool) {
	value, status := decodeThresholdResponse(raw, err, fields, nullable, valid)
	if status != 200 {
		httpapi.WriteError(w, status)
		return
	}
	httpapi.WriteJSON(w, 200, value)
}

func (a Merchants) GetOperatorDeliveryThresholdPolicy(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetOperatorDeliveryThresholdPolicy(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	writeThresholdResult(w, raw, err, thresholdPolicyFields, nil, validThresholdPolicy)
}

func (a Merchants) PublishOperatorDeliveryThresholdPolicy(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 2048, "requestId", "expectedVersion", "allowStoreMinimum", "allowStoreFreeThreshold")
	key, kOK := httpapi.ParseCanonicalUUID(f["requestId"])
	version, vOK := httpapi.ParseStrictInt64(f["expectedVersion"], 0, maxThresholdInteger-1)
	minimum, mOK := f["allowStoreMinimum"].(bool)
	free, fOK := f["allowStoreFreeThreshold"].(bool)
	if !ok || !kOK || !vOK || !mOK || !fOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.PublishOperatorDeliveryThresholdPolicy(r.Context(), queries.PublishOperatorDeliveryThresholdPolicyParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, RequestKey: pgtype.UUID{Bytes: key, Valid: true},
		ExpectedVersion: version, AllowStoreMinimum: minimum, AllowStoreFreeThreshold: free,
	})
	writeThresholdResult(w, raw, err, thresholdPolicyFields, nil, func(p httpapi.DeliveryThresholdPolicy) bool {
		return validThresholdPolicy(p) && p.Version == version+1 && p.AllowStoreMinimum == minimum && p.AllowStoreFreeThreshold == free
	})
}

func (a Merchants) GetStoreDeliveryThresholds(w http.ResponseWriter, r *http.Request, store int64, _ httpapi.GetStoreDeliveryThresholdsParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	if _, ok = a.requireLinkedPersonID(w, r, subject); !ok {
		return
	}
	raw, err := a.queries.GetStoreDeliveryThresholds(r.Context(), queries.GetStoreDeliveryThresholdsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store,
	})
	writeThresholdResult(w, raw, err, storeThresholdFields, nullableThresholdFields,
		func(p httpapi.StoreDeliveryThresholds) bool { return validStoreThresholds(p, store) })
}

func parseThresholdAmount(value any) (pgtype.Int8, bool) {
	if value == nil {
		return pgtype.Int8{}, true
	}
	amount, ok := httpapi.ParseStrictInt64(value, 0, maxThresholdInteger)
	return pgtype.Int8{Int64: amount, Valid: ok}, ok
}

func (a Merchants) SaveStoreDeliveryThresholds(w http.ResponseWriter, r *http.Request, store int64, _ httpapi.SaveStoreDeliveryThresholdsParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidJSONContentType(r) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeNullableObjectFields(r.Body, 2048, []string{"currency", "minimumMinor", "freeThresholdMinor"},
		"requestId", "expectedVersion", "expectedPlatformVersion", "currency", "minimumMinor", "freeThresholdMinor")
	key, kOK := httpapi.ParseCanonicalUUID(f["requestId"])
	version, vOK := httpapi.ParseStrictInt64(f["expectedVersion"], 0, maxThresholdInteger-1)
	platform, pOK := httpapi.ParseStrictInt64(f["expectedPlatformVersion"], 0, maxThresholdInteger)
	minimum, mOK := parseThresholdAmount(f["minimumMinor"])
	free, fOK := parseThresholdAmount(f["freeThresholdMinor"])
	var currency pgtype.Text
	cOK := f["currency"] == nil
	if value, isString := f["currency"].(string); isString && validThresholdCurrency(value) {
		currency = pgtype.Text{String: value, Valid: true}
		cOK = true
	}
	if !ok || !kOK || !vOK || !pOK || !mOK || !fOK || !cOK || currency.Valid != (minimum.Valid || free.Valid) {
		httpapi.WriteError(w, 400)
		return
	}
	if _, ok = a.requireLinkedPersonID(w, r, subject); !ok {
		return
	}
	raw, err := a.queries.SaveStoreDeliveryThresholds(r.Context(), queries.SaveStoreDeliveryThresholdsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: store, RequestKey: pgtype.UUID{Bytes: key, Valid: true},
		ExpectedVersion: version, ExpectedPlatformVersion: platform, Currency: currency, MinimumMinor: minimum, FreeThresholdMinor: free,
	})
	writeThresholdResult(w, raw, err, storeThresholdFields, nullableThresholdFields, func(p httpapi.StoreDeliveryThresholds) bool {
		var c *string
		var m, f *int64
		if currency.Valid {
			c = &currency.String
		}
		if minimum.Valid {
			m = &minimum.Int64
		}
		if free.Valid {
			f = &free.Int64
		}
		// When the platform version is unchanged since this command, a
		// permitted setting must be effective immediately.
		var effectiveMinimum, effectiveFree *int64
		if p.AllowStoreMinimum {
			effectiveMinimum = m
		}
		if p.AllowStoreFreeThreshold {
			effectiveFree = f
		}
		return validStoreThresholds(p, store) && p.Version == version+1 &&
			sameThresholdValue(p.Currency, c) && sameThresholdValue(p.MinimumMinor, m) && sameThresholdValue(p.FreeThresholdMinor, f) &&
			(p.PlatformVersion != platform || (sameThresholdValue(p.EffectiveMinimumMinor, effectiveMinimum) &&
				sameThresholdValue(p.EffectiveFreeThresholdMinor, effectiveFree)))
	})
}

func (a Merchants) GetPublicStoreDeliveryThresholds(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.GetPublicStoreDeliveryThresholds(r.Context(), id)
	writeThresholdResult(w, raw, err,
		[]string{"storeId", "version", "platformVersion", "currency", "minimumMinor", "freeThresholdMinor", "requiresReview"},
		nullableThresholdFields, func(p httpapi.PublicStoreDeliveryThresholds) bool {
			if p.StoreId != id || p.Version < 0 || p.Version > maxThresholdInteger ||
				p.PlatformVersion < 0 || p.PlatformVersion > maxThresholdInteger ||
				(p.Version > 0 && p.PlatformVersion == 0) ||
				(p.Currency != nil && !validThresholdCurrency(*p.Currency)) ||
				(p.Currency == nil && (p.MinimumMinor != nil || p.FreeThresholdMinor != nil)) ||
				(p.Version == 0 && (p.Currency != nil || p.RequiresReview)) {
				return false
			}
			for _, amount := range []*int64{p.MinimumMinor, p.FreeThresholdMinor} {
				if amount != nil && (*amount < 0 || *amount > maxThresholdInteger) {
					return false
				}
			}
			return true
		})
}
