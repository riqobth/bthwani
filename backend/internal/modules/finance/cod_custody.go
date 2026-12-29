package finance

import (
	"encoding/json"
	"io"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeCodRequest(body io.Reader) (uuid.UUID, bool) {
	f, ok := httpapi.DecodeStringFields(body, 4096, "requestId")
	if !ok {
		return uuid.Nil, false
	}
	reqID, validRequest := httpapi.ParseNonNilUUID(f["requestId"])
	if !validRequest {
		return uuid.Nil, false
	}
	return reqID, true
}

func validCodCustodyRecord(rec httpapi.CodCustodyRecord) bool {
	if rec.CollectionMode != nil && (*rec.CollectionMode != httpapi.Retain || rec.Status != httpapi.CodCustodyRecordStatusCollected) {
		return false
	}
	if !httpapi.ValidSafeID(rec.OrderId) || !httpapi.ValidSafeID(rec.CaptainPersonId) ||
		!httpapi.ValidSafeID(rec.StoreId) || !httpapi.ValidSafeID(rec.AmountMinor) ||
		!httpapi.ValidSafeID(rec.CollectEntryId) || !rec.Status.Valid() ||
		len(rec.Currency) != 3 || rec.CollectedAt.IsZero() {
		return false
	}
	if rec.Status == httpapi.CodCustodyRecordStatusHandedOver {
		return rec.HandoverEntryId != nil && httpapi.ValidSafeID(*rec.HandoverEntryId) &&
			rec.HandedOverAt != nil && !rec.HandedOverAt.IsZero()
	}
	return rec.HandoverEntryId == nil && rec.HandedOverAt == nil
}

func respondCodJSON(w http.ResponseWriter, raw []byte, err error, valid func([]byte) bool) {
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
	if len(raw) == 0 || !valid(raw) {
		httpapi.WriteError(w, 503)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpapi.WriteJSON(w, 200, json.RawMessage(raw))
}

func validCodRecordBytes(raw []byte) bool {
	var rec httpapi.CodCustodyRecord
	return json.Unmarshal(raw, &rec) == nil && validCodCustodyRecord(rec)
}

func validCodRecordListBytes(raw []byte) bool {
	var list []httpapi.CodCustodyRecord
	if json.Unmarshal(raw, &list) != nil || list == nil {
		return false
	}
	for _, rec := range list {
		if !validCodCustodyRecord(rec) {
			return false
		}
	}
	return true
}

func validCaptainCodSummaryBytes(raw []byte) bool {
	var summary httpapi.CaptainCodCustodySummary
	if json.Unmarshal(raw, &summary) != nil || summary.Balances == nil ||
		summary.PendingOrders == nil || summary.Records == nil || summary.Discrepancies == nil {
		return false
	}
	for _, b := range summary.Balances {
		if len(b.Currency) != 3 || b.BalanceMinor < 0 {
			return false
		}
	}
	if summary.Coverage != nil {
		for _, b := range *summary.Coverage {
			if len(b.Currency) != 3 || b.AvailableMinor < 0 || b.ReservedMinor < 0 ||
				b.AvailableMinor > 9007199254740991 || b.ReservedMinor > 9007199254740991 {
				return false
			}
		}
	}
	for _, p := range summary.PendingOrders {
		if !httpapi.ValidSafeID(p.OrderId) || !httpapi.ValidSafeID(p.StoreId) ||
			len(p.Currency) != 3 || !httpapi.ValidSafeID(p.TotalMinor) {
			return false
		}
	}
	for _, r := range summary.Records {
		if !validCodCustodyRecord(r) {
			return false
		}
	}
	for _, r := range summary.Discrepancies {
		if !validCodDiscrepancy(r) {
			return false
		}
	}
	return true
}

func (a Finance) GetCaptainCodCustody(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.ListCaptainCodCustody(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	respondCodJSON(w, raw, err, validCaptainCodSummaryBytes)
}

func (a Finance) RecordCaptainCodCollection(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "netCashMinor")
	reqID, validID := httpapi.ParseCanonicalUUID(fields["requestId"])
	net, validNet := httpapi.ParseStrictInt64(fields["netCashMinor"], 1, 9007199254740991)
	if !ok || !validID || !validNet || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.RecordCodCollectionActual(r.Context(), financequeries.RecordCodCollectionActualParams{
		Subject:     pgtype.UUID{Bytes: subject, Valid: true},
		TargetOrder: id,
		RequestKey:  pgtype.UUID{Bytes: reqID, Valid: true},
		Net:         net,
	})
	respondCodJSON(w, raw, err, validCodRecordBytes)
}

func (a Finance) ListOperatorCodCustody(w http.ResponseWriter, r *http.Request) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	raw, err := a.queries.ListOperatorCodCustody(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	respondCodJSON(w, raw, err, validCodRecordListBytes)
}

func (a Finance) SettleOperatorCodHandover(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	reqID, ok := decodeCodRequest(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SettleCodHandover(r.Context(), financequeries.SettleCodHandoverParams{
		OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true},
		TargetOrder:     id,
		RequestKey:      pgtype.UUID{Bytes: reqID, Valid: true},
	})
	respondCodJSON(w, raw, err, validCodRecordBytes)
}
