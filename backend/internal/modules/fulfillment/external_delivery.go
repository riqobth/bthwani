package fulfillment

import (
	"context"
	"encoding/json"
	"math"
	"net/http"
	"strconv"
	"strings"
	"time"
	"unicode"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

const (
	externalDeliveryMaxBodyBytes     = 4096
	externalDeliveryMaxDistanceMeter = 200_000
	externalDeliveryMaxRevision      = int64(9007199254740991)
)

// ExternalDeliveryQuoteInput holds validated fields for requesting a standalone
// delivery fee quote for an external order.
// STRICT INVARIANT: No goods value field is accepted or stored.
type ExternalDeliveryQuoteInput struct {
	RequestID       uuid.UUID
	PickupStoreName string
	PickupCity      string
	PickupAddress   string
	RecipientName   string
	RecipientPhone  string
	DropoffAddress  string
	DropoffLat      *float64
	DropoffLng      *float64
	DistanceMeters  int32
	Currency        string
}

// ExternalDeliveryRecord represents the JSON payload returned by the
// fulfillment external delivery routines.
type ExternalDeliveryRecord struct {
	ID                 int64      `json:"id"`
	RequestID          uuid.UUID  `json:"requestId"`
	StoreID            int64      `json:"storeId"`
	MerchantPersonID   int64      `json:"merchantPersonId"`
	PickupStoreName    string     `json:"pickupStoreName"`
	PickupCity         string     `json:"pickupCity"`
	PickupAddress      string     `json:"pickupAddress"`
	RecipientName      string     `json:"recipientName"`
	RecipientPhone     string     `json:"recipientPhone"`
	DropoffAddress     string     `json:"dropoffAddress"`
	DropoffLat         *float64   `json:"dropoffLat"`
	DropoffLng         *float64   `json:"dropoffLng"`
	DistanceMeters     int32      `json:"distanceMeters"`
	QuotedFeeMinor     int64      `json:"quotedFeeMinor"`
	Currency           string     `json:"currency"`
	State              string     `json:"state"`
	Revision           int64      `json:"revision"`
	ConsentConfirmed   bool       `json:"consentConfirmed"`
	ConsentConfirmedAt *time.Time `json:"consentConfirmedAt"`
	CancelReason       *string    `json:"cancelReason"`
	CreatedAt          time.Time  `json:"createdAt"`
	UpdatedAt          time.Time  `json:"updatedAt"`
}

// ExternalDeliveryStore abstracts persistence for external delivery requests.
type ExternalDeliveryStore interface {
	QuoteExternalDelivery(ctx context.Context, subject uuid.UUID, storeID int64, input ExternalDeliveryQuoteInput) ([]byte, error)
	ReadExternalDelivery(ctx context.Context, subject uuid.UUID, storeID, id int64) ([]byte, error)
	ConfirmExternalDelivery(ctx context.Context, subject uuid.UUID, storeID, id, expectedRevision int64, consentConfirmed bool) ([]byte, error)
	CancelExternalDelivery(ctx context.Context, subject uuid.UUID, storeID, id, expectedRevision int64, reason *string) ([]byte, error)
}

// ExternalDeliveryHandler handles HTTP requests for Store external deliveries.
type ExternalDeliveryHandler struct {
	store         ExternalDeliveryStore
	linkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	ownsStore     func(context.Context, uuid.UUID, int64) (bool, error)
}

// NewExternalDeliveryHandler constructs an ExternalDeliveryHandler.
func NewExternalDeliveryHandler(
	store ExternalDeliveryStore,
	linkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool),
	ownsStore func(context.Context, uuid.UUID, int64) (bool, error),
) *ExternalDeliveryHandler {
	return &ExternalDeliveryHandler{
		store:         store,
		linkedSubject: linkedSubject,
		ownsStore:     ownsStore,
	}
}

// RegisterRoutes mounts the Store external delivery HTTP endpoints on mux.
func (h *ExternalDeliveryHandler) RegisterRoutes(mux *http.ServeMux) {
	mux.HandleFunc("POST /fulfillment/stores/{storeId}/external-deliveries/quote", h.Quote)
	mux.HandleFunc("GET /fulfillment/stores/{storeId}/external-deliveries/{id}", h.Read)
	mux.HandleFunc("POST /fulfillment/stores/{storeId}/external-deliveries/{id}/confirm", h.Confirm)
	mux.HandleFunc("POST /fulfillment/stores/{storeId}/external-deliveries/{id}/cancel", h.Cancel)
}

type sqlExternalDeliveryStore struct {
	queries *queries.Queries
}

func (s sqlExternalDeliveryStore) QuoteExternalDelivery(ctx context.Context, subject uuid.UUID, storeID int64, input ExternalDeliveryQuoteInput) ([]byte, error) {
	var lat, lng pgtype.Float8
	if input.DropoffLat != nil {
		lat = pgtype.Float8{Float64: *input.DropoffLat, Valid: true}
	}
	if input.DropoffLng != nil {
		lng = pgtype.Float8{Float64: *input.DropoffLng, Valid: true}
	}
	return s.queries.QuoteExternalDelivery(ctx, queries.QuoteExternalDeliveryParams{
		Subject:         pgtype.UUID{Bytes: subject, Valid: true},
		RequestID:       pgtype.UUID{Bytes: input.RequestID, Valid: true},
		StoreID:         storeID,
		PickupStoreName: input.PickupStoreName,
		PickupCity:      input.PickupCity,
		PickupAddress:   input.PickupAddress,
		RecipientName:   input.RecipientName,
		RecipientPhone:  input.RecipientPhone,
		DropoffAddress:  input.DropoffAddress,
		DropoffLat:      lat,
		DropoffLng:      lng,
		DistanceMeters:  input.DistanceMeters,
		Currency:        input.Currency,
	})
}

func (s sqlExternalDeliveryStore) ReadExternalDelivery(ctx context.Context, subject uuid.UUID, storeID, id int64) ([]byte, error) {
	return s.queries.ReadExternalDelivery(ctx, queries.ReadExternalDeliveryParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true},
		ID:      id,
		StoreID: storeID,
	})
}

func (s sqlExternalDeliveryStore) ConfirmExternalDelivery(ctx context.Context, subject uuid.UUID, storeID, id, expectedRevision int64, consentConfirmed bool) ([]byte, error) {
	return s.queries.ConfirmExternalDelivery(ctx, queries.ConfirmExternalDeliveryParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		ID:               id,
		StoreID:          storeID,
		ExpectedRevision: expectedRevision,
		ConsentConfirmed: consentConfirmed,
	})
}

func (s sqlExternalDeliveryStore) CancelExternalDelivery(ctx context.Context, subject uuid.UUID, storeID, id, expectedRevision int64, reason *string) ([]byte, error) {
	var r pgtype.Text
	if reason != nil {
		r = pgtype.Text{String: *reason, Valid: true}
	}
	return s.queries.CancelExternalDelivery(ctx, queries.CancelExternalDeliveryParams{
		Subject:          pgtype.UUID{Bytes: subject, Valid: true},
		ID:               id,
		StoreID:          storeID,
		ExpectedRevision: expectedRevision,
		Reason:           r,
	})
}

// ExternalDeliveryHandler returns the wired handler for OpenAPI ServerInterface delegation.
func (f *Fulfillment) ExternalDeliveryHandler() *ExternalDeliveryHandler {
	var store ExternalDeliveryStore
	if f.queries != nil {
		store = sqlExternalDeliveryStore{queries: f.queries}
	}
	return NewExternalDeliveryHandler(store, f.linkedSubject, f.ownsStore)
}

// RegisterExternalDeliveryRoutes mounts the Store external delivery routes on mux.
func (f *Fulfillment) RegisterExternalDeliveryRoutes(mux *http.ServeMux) {
	var store ExternalDeliveryStore
	if f.queries != nil {
		store = sqlExternalDeliveryStore{queries: f.queries}
	}
	h := NewExternalDeliveryHandler(store, f.linkedSubject, f.ownsStore)
	h.RegisterRoutes(mux)
}

func validExternalDeliveryText(raw string, minLen, maxLen int) (string, bool) {
	trimmed := strings.TrimSpace(raw)
	n := len([]rune(trimmed))
	if n < minLen || n > maxLen {
		return "", false
	}
	for _, r := range trimmed {
		if unicode.IsControl(r) {
			return "", false
		}
	}
	return trimmed, true
}

func parseExternalDeliveryPathID(raw string) (int64, bool) {
	if raw == "" || strings.HasPrefix(raw, "0") || strings.HasPrefix(raw, "-") || strings.HasPrefix(raw, "+") {
		return 0, false
	}
	id, err := strconv.ParseInt(raw, 10, 64)
	if err != nil || !httpapi.ValidSafeID(id) {
		return 0, false
	}
	return id, true
}

func parseOptionalCoord(fields map[string]any, key string, minVal, maxVal float64) (*float64, bool) {
	raw, exists := fields[key]
	if !exists || raw == nil {
		return nil, true
	}
	var val float64
	switch v := raw.(type) {
	case json.Number:
		parsed, err := v.Float64()
		if err != nil {
			return nil, false
		}
		val = parsed
	case float64:
		val = v
	default:
		return nil, false
	}
	if math.IsNaN(val) || math.IsInf(val, 0) || val < minVal || val > maxVal {
		return nil, false
	}
	return &val, true
}

func (h *ExternalDeliveryHandler) authorizeStore(w http.ResponseWriter, r *http.Request) (uuid.UUID, int64, bool) {
	if h == nil || h.linkedSubject == nil || h.ownsStore == nil {
		httpapi.WriteError(w, 503)
		return uuid.Nil, 0, false
	}
	subject, ok := h.linkedSubject(w, r)
	if !ok {
		return uuid.Nil, 0, false
	}
	storeID, ok := parseExternalDeliveryPathID(r.PathValue("storeId"))
	if !ok {
		httpapi.WriteError(w, 400)
		return uuid.Nil, 0, false
	}
	owns, err := h.ownsStore(r.Context(), subject, storeID)
	if err != nil {
		httpapi.WriteError(w, 503)
		return uuid.Nil, 0, false
	}
	if !owns {
		httpapi.WriteError(w, 403)
		return uuid.Nil, 0, false
	}
	if h.store == nil {
		httpapi.WriteError(w, 503)
		return uuid.Nil, 0, false
	}
	return subject, storeID, true
}

func writeExternalDeliveryResult(w http.ResponseWriter, raw []byte, err error) {
	if err != nil {
		if code, ok := httpapi.PGErrorCode(err); ok && (code == "40001" || code == "BS002") {
			httpapi.WriteError(w, 409)
			return
		}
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
	var payload ExternalDeliveryRecord
	if json.Unmarshal(raw, &payload) != nil {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, payload)
}

func (h *ExternalDeliveryHandler) Quote(w http.ResponseWriter, r *http.Request) {
	subject, storeID, ok := h.authorizeStore(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) || r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	// Strictly allow only delivery quote fields; unknown fields (e.g. goodsValueMinor) are rejected.
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(
		r.Body,
		externalDeliveryMaxBodyBytes,
		[]string{
			"requestId",
			"pickupCity",
			"pickupAddress",
			"recipientName",
			"recipientPhone",
			"dropoffAddress",
			"distanceMeters",
		},
		[]string{
			"pickupStoreName",
			"dropoffLat",
			"dropoffLng",
			"currency",
		},
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}

	reqID, okID := httpapi.ParseCanonicalUUID(fields["requestId"])
	if !okID || reqID == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}

	var pickupStoreName string
	if rawStoreName, exists := fields["pickupStoreName"]; exists && rawStoreName != nil {
		s, isStr := rawStoreName.(string)
		if !isStr {
			httpapi.WriteError(w, 400)
			return
		}
		trimmed, okSN := validExternalDeliveryText(s, 0, 120)
		if !okSN {
			httpapi.WriteError(w, 400)
			return
		}
		pickupStoreName = trimmed
	}

	rawPickupCity, okPC := fields["pickupCity"].(string)
	pickupCity, validPC := validExternalDeliveryText(rawPickupCity, 1, 80)
	if !okPC || !validPC {
		httpapi.WriteError(w, 400)
		return
	}

	rawPickupAddr, okPA := fields["pickupAddress"].(string)
	pickupAddr, validPA := validExternalDeliveryText(rawPickupAddr, 1, 240)
	if !okPA || !validPA {
		httpapi.WriteError(w, 400)
		return
	}

	rawRecipientName, okRN := fields["recipientName"].(string)
	recipientName, validRN := validExternalDeliveryText(rawRecipientName, 1, 120)
	if !okRN || !validRN {
		httpapi.WriteError(w, 400)
		return
	}

	rawRecipientPhone, okRP := fields["recipientPhone"].(string)
	recipientPhone, validRP := validExternalDeliveryText(rawRecipientPhone, 6, 32)
	if !okRP || !validRP {
		httpapi.WriteError(w, 400)
		return
	}

	rawDropoffAddr, okDA := fields["dropoffAddress"].(string)
	dropoffAddr, validDA := validExternalDeliveryText(rawDropoffAddr, 1, 240)
	if !okDA || !validDA {
		httpapi.WriteError(w, 400)
		return
	}

	dropoffLat, okLat := parseOptionalCoord(fields, "dropoffLat", -90, 90)
	dropoffLng, okLng := parseOptionalCoord(fields, "dropoffLng", -180, 180)
	if !okLat || !okLng || ((dropoffLat == nil) != (dropoffLng == nil)) {
		httpapi.WriteError(w, 400)
		return
	}

	distanceMeters, okDist := httpapi.ParseStrictInt32(fields["distanceMeters"], 0, externalDeliveryMaxDistanceMeter)
	if !okDist {
		httpapi.WriteError(w, 400)
		return
	}

	currency := "YER"
	if rawCurrency, exists := fields["currency"]; exists && rawCurrency != nil {
		s, isStr := rawCurrency.(string)
		if !isStr {
			httpapi.WriteError(w, 400)
			return
		}
		trimmed := strings.ToUpper(strings.TrimSpace(s))
		if !httpapi.ValidCurrencyCodeSyntax(trimmed) {
			httpapi.WriteError(w, 400)
			return
		}
		currency = trimmed
	}

	raw, err := h.store.QuoteExternalDelivery(r.Context(), subject, storeID, ExternalDeliveryQuoteInput{
		RequestID:       reqID,
		PickupStoreName: pickupStoreName,
		PickupCity:      pickupCity,
		PickupAddress:   pickupAddr,
		RecipientName:   recipientName,
		RecipientPhone:  recipientPhone,
		DropoffAddress:  dropoffAddr,
		DropoffLat:      dropoffLat,
		DropoffLng:      dropoffLng,
		DistanceMeters:  distanceMeters,
		Currency:        currency,
	})
	writeExternalDeliveryResult(w, raw, err)
}

func (h *ExternalDeliveryHandler) Read(w http.ResponseWriter, r *http.Request) {
	subject, storeID, ok := h.authorizeStore(w, r)
	if !ok {
		return
	}
	id, ok := parseExternalDeliveryPathID(r.PathValue("id"))
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := h.store.ReadExternalDelivery(r.Context(), subject, storeID, id)
	writeExternalDeliveryResult(w, raw, err)
}

func (h *ExternalDeliveryHandler) Confirm(w http.ResponseWriter, r *http.Request) {
	subject, storeID, ok := h.authorizeStore(w, r)
	if !ok {
		return
	}
	id, ok := parseExternalDeliveryPathID(r.PathValue("id"))
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	if !httpapi.ValidJSONContentType(r) || r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFields(
		r.Body,
		1024,
		"expectedRevision",
		"consentConfirmed",
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	expectedRevision, okRev := httpapi.ParseStrictInt64(fields["expectedRevision"], 1, externalDeliveryMaxRevision)
	if !okRev {
		httpapi.WriteError(w, 400)
		return
	}
	consentConfirmed, okConsent := fields["consentConfirmed"].(bool)
	if !okConsent || !consentConfirmed {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := h.store.ConfirmExternalDelivery(r.Context(), subject, storeID, id, expectedRevision, consentConfirmed)
	writeExternalDeliveryResult(w, raw, err)
}

func (h *ExternalDeliveryHandler) Cancel(w http.ResponseWriter, r *http.Request) {
	subject, storeID, ok := h.authorizeStore(w, r)
	if !ok {
		return
	}
	id, ok := parseExternalDeliveryPathID(r.PathValue("id"))
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	if !httpapi.ValidJSONContentType(r) || r.Body == nil {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeObjectFieldsWithOptional(
		r.Body,
		1024,
		[]string{"expectedRevision"},
		[]string{"reason"},
	)
	if !valid {
		httpapi.WriteError(w, 400)
		return
	}
	expectedRevision, okRev := httpapi.ParseStrictInt64(fields["expectedRevision"], 1, externalDeliveryMaxRevision)
	if !okRev {
		httpapi.WriteError(w, 400)
		return
	}
	var reason *string
	if rawReason, exists := fields["reason"]; exists && rawReason != nil {
		s, isStr := rawReason.(string)
		if !isStr {
			httpapi.WriteError(w, 400)
			return
		}
		trimmed, okReason := validExternalDeliveryText(s, 0, 240)
		if !okReason {
			httpapi.WriteError(w, 400)
			return
		}
		if trimmed != "" {
			reason = &trimmed
		}
	}
	raw, err := h.store.CancelExternalDelivery(r.Context(), subject, storeID, id, expectedRevision, reason)
	writeExternalDeliveryResult(w, raw, err)
}
