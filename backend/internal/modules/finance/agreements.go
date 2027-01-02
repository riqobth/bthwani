package finance

import (
	"encoding/json"
	"io"
	"net/http"
	"strconv"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

// PreviewOperatorStoreAgreements compares existing synthetic versions without
// creating an order or changing agreement or ledger evidence.
func (a Finance) PreviewOperatorStoreAgreements(w http.ResponseWriter, r *http.Request, id int64, params httpapi.PreviewOperatorStoreAgreementsParams) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	query := r.URL.Query()
	if !httpapi.ValidSafeID(id) || params.TotalMinor < 0 || params.TotalMinor > 9007199254740991 ||
		len(query) != 1 || len(query["totalMinor"]) != 1 || query.Get("totalMinor") != strconv.FormatInt(params.TotalMinor, 10) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.PreviewOperatorAgreements(r.Context(), financequeries.PreviewOperatorAgreementsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, SampleMinor: params.TotalMinor,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if data == nil {
		httpapi.WriteError(w, 404)
		return
	}
	var rows []httpapi.SyntheticAgreementPreview
	if json.Unmarshal(data, &rows) != nil || rows == nil {
		httpapi.WriteError(w, 503)
		return
	}
	seen := make(map[uuid.UUID]bool, len(rows))
	for _, row := range rows {
		v := row.Version
		bps := int64(v.CommissionBps)
		if bps < 0 || bps > 5000 {
			httpapi.WriteError(w, 503)
			return
		}
		fee := params.TotalMinor/10000*bps + params.TotalMinor%10000*bps/10000
		if v.StoreId != id || v.VersionId == uuid.Nil || seen[v.VersionId] || !httpapi.ValidCurrencyCodeSyntax(v.Currency) ||
			v.CommissionBasis != "order_total" || (v.Collector != "platform" && !(v.Collector == "store" && (v.PaymentMode == "cash" || v.PaymentMode == "choice"))) ||
			(v.PaymentMode != "wallet" && v.PaymentMode != "cash" && v.PaymentMode != "mixed" && v.PaymentMode != "choice") || v.Rounding != "truncate_minor" || v.Scope != "synthetic_preview" ||
			!v.EffectiveFrom.Before(v.EffectiveUntil) || (v.Reviewed && !v.Consented) || (v.Scheduled && !v.Reviewed) ||
			row.TotalMinor != params.TotalMinor || row.CommissionMinor != fee || row.MerchantMinor != params.TotalMinor-fee {
			httpapi.WriteError(w, 503)
			return
		}
		seen[v.VersionId] = true
	}
	httpapi.WriteJSON(w, 200, rows)
}

func (a Finance) ListMerchantAgreementVersions(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	data, err := a.queries.ListMerchantAgreementVersions(r.Context(), financequeries.ListMerchantAgreementVersionsParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if data == nil {
		httpapi.WriteError(w, 404)
		return
	}
	var versions []httpapi.MerchantAgreementVersion
	if json.Unmarshal(data, &versions) != nil || versions == nil {
		httpapi.WriteError(w, 503)
		return
	}
	seen := make(map[uuid.UUID]bool, len(versions))
	for _, v := range versions {
		if v.StoreId != id || v.VersionId == uuid.Nil || seen[v.VersionId] ||
			!httpapi.ValidCurrencyCodeSyntax(v.Currency) || v.CommissionBps < 0 || v.CommissionBps > 5000 ||
			v.CommissionBasis != "order_total" || (v.Collector != "platform" && !(v.Collector == "store" && (v.PaymentMode == "cash" || v.PaymentMode == "choice"))) || (v.PaymentMode != "wallet" && v.PaymentMode != "cash" && v.PaymentMode != "mixed" && v.PaymentMode != "choice") ||
			v.Rounding != "truncate_minor" || v.Scope != "synthetic_preview" ||
			!v.EffectiveFrom.Before(v.EffectiveUntil) || (v.Reviewed && !v.Consented) || (v.Scheduled && !v.Reviewed) {
			httpapi.WriteError(w, 503)
			return
		}
		seen[v.VersionId] = true
	}
	httpapi.WriteJSON(w, 200, versions)
}

func (a Finance) ConsentMerchantAgreementVersion(w http.ResponseWriter, r *http.Request, id int64, versionId uuid.UUID) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || versionId == uuid.Nil {
		httpapi.WriteError(w, 400)
		return
	}
	// The immutable version in the path is the complete intent. Reject other input.
	data, err := io.ReadAll(io.LimitReader(r.Body, 1))
	if err != nil || len(data) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	receipt, err := a.queries.ConsentMerchantAgreementVersion(r.Context(), financequeries.ConsentMerchantAgreementVersionParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, TargetVersion: pgtype.UUID{Bytes: versionId, Valid: true},
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case !receipt.Valid:
		httpapi.WriteError(w, 404)
	case uuid.UUID(receipt.Bytes) == uuid.Nil:
		httpapi.WriteError(w, 409)
	default:
		httpapi.WriteJSON(w, 200, httpapi.AgreementConsentReceipt{VersionId: versionId, EvidenceRef: uuid.UUID(receipt.Bytes)})
	}
}
