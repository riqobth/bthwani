package finance

import (
	"encoding/json"
	"net/http"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validCodDiscrepancy(v httpapi.CodDiscrepancy) bool {
	return httpapi.ValidSafeID(v.OrderId) && httpapi.ValidSafeID(v.CaptainPersonId) &&
		httpapi.ValidSafeID(v.StoreId) && httpapi.ValidSafeID(v.ExpectedMinor) &&
		v.NetCashMinor >= 0 && v.NetCashMinor <= 9007199254740991 &&
		v.DifferenceMinor != 0 && v.DifferenceMinor == v.NetCashMinor-v.ExpectedMinor &&
		len(v.Currency) == 3 && v.Currency[0] >= 'A' && v.Currency[0] <= 'Z' &&
		v.Currency[1] >= 'A' && v.Currency[1] <= 'Z' && v.Currency[2] >= 'A' && v.Currency[2] <= 'Z' &&
		uuid.UUID(v.RequestId) != uuid.Nil && !v.CreatedAt.IsZero() && v.Status == httpapi.CodDiscrepancyStatusUnderReview
}

func validCodDiscrepancyBytes(raw []byte, order int64) bool {
	var v httpapi.CodDiscrepancy
	return json.Unmarshal(raw, &v) == nil && validCodDiscrepancy(v) && v.OrderId == order
}

func (a Finance) ReportCaptainCodDiscrepancy(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "netCashMinor")
	key, keyOK := httpapi.ParseCanonicalUUID(fields["requestId"])
	net, netOK := httpapi.ParseStrictInt64(fields["netCashMinor"], 0, 9007199254740991)
	if !ok || !keyOK || !netOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReportCodDiscrepancy(r.Context(), queries.ReportCodDiscrepancyParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: id,
		RequestKey: pgtype.UUID{Bytes: key, Valid: true}, Net: net,
	})
	respondCodJSON(w, raw, err, func(b []byte) bool {
		var v httpapi.CodDiscrepancy
		return json.Unmarshal(b, &v) == nil && validCodDiscrepancy(v) &&
			v.OrderId == id && uuid.UUID(v.RequestId) == key && v.NetCashMinor == net
	})
}

func (a Finance) ReadCaptainCodDiscrepancy(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadCaptainCodDiscrepancy(r.Context(), queries.ReadCaptainCodDiscrepancyParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: id,
	})
	respondCodJSON(w, raw, err, func(b []byte) bool { return validCodDiscrepancyBytes(b, id) })
}

func codDiscrepancyBefore(r *http.Request) (pgtype.Int8, bool) {
	query := r.URL.Query()
	var before pgtype.Int8
	if len(query) > 1 || (len(query) == 1 && (len(query["before"]) != 1 || query.Get("before") == "")) {
		return before, false
	}
	if value := query.Get("before"); value != "" {
		n, err := strconv.ParseInt(value, 10, 64)
		if err != nil || !httpapi.ValidSafeID(n) || strconv.FormatInt(n, 10) != value {
			return before, false
		}
		before = pgtype.Int8{Int64: n, Valid: true}
	}
	return before, true
}

func validCodDiscrepancyPage(b []byte, before pgtype.Int8, limit int) bool {
	var rows []httpapi.CodDiscrepancy
	if json.Unmarshal(b, &rows) != nil || rows == nil || len(rows) > limit {
		return false
	}
	for i, row := range rows {
		if !validCodDiscrepancy(row) || (before.Valid && row.OrderId >= before.Int64) ||
			(i > 0 && row.OrderId >= rows[i-1].OrderId) {
			return false
		}
	}
	return true
}

func (a Finance) ListCaptainCodDiscrepancies(w http.ResponseWriter, r *http.Request, _ httpapi.ListCaptainCodDiscrepanciesParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	before, ok := codDiscrepancyBefore(r)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ListCaptainCodDiscrepancies(r.Context(), queries.ListCaptainCodDiscrepanciesParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeOrder: before,
	})
	respondCodJSON(w, raw, err, func(b []byte) bool { return validCodDiscrepancyPage(b, before, 100) })
}

func (a Finance) ListOperatorCodDiscrepancies(w http.ResponseWriter, r *http.Request, _ httpapi.ListOperatorCodDiscrepanciesParams) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	before, ok := codDiscrepancyBefore(r)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ListOperatorCodDiscrepancies(r.Context(), queries.ListOperatorCodDiscrepanciesParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, BeforeOrder: before,
	})
	respondCodJSON(w, raw, err, func(b []byte) bool { return validCodDiscrepancyPage(b, before, 200) })
}
