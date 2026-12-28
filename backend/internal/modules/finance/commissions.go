package finance

import (
	"encoding/json"
	"io"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func decodeOrderSettle(body io.Reader) (int32, bool) {
	fields, ok := httpapi.DecodeObjectFields(body, 4096, "commissionBps")
	if !ok {
		return 0, false
	}
	return httpapi.ParseStrictInt32(fields["commissionBps"], 0, 5000)
}

func (a Finance) ListOperatorStoreCommissions(w http.ResponseWriter, r *http.Request) {
	policies, ok := a.readStoreCommissionPolicies(w, r)
	if !ok {
		return
	}
	out := make([]httpapi.StoreCommission, 0, len(policies))
	for _, v := range policies {
		out = append(out, httpapi.StoreCommission{
			StoreId: v.StoreId, StoreName: v.StoreName, CommissionBps: v.CommissionBps,
		})
	}
	httpapi.WriteJSON(w, 200, out)
}

func validCommissionPolicy(p httpapi.StoreCommissionPolicy) bool {
	return httpapi.ValidSafeID(p.StoreId) && p.StoreName != "" && p.CommissionBps >= 0 && p.CommissionBps <= 5000 &&
		p.Revision >= 0 && p.Revision <= 9007199254740991
}

// Both read contracts use the same subject-bound Finance operation. The early
// HTTP role check alone cannot protect a read from concurrent revocation.
func (a Finance) readStoreCommissionPolicies(w http.ResponseWriter, r *http.Request) ([]httpapi.StoreCommissionPolicy, bool) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return nil, false
	}
	raw, err := a.queries.ListOperatorStoreCommissionPolicies(r.Context(), pgtype.UUID{Bytes: subject, Valid: true})
	if err != nil {
		httpapi.WriteError(w, 503)
		return nil, false
	}
	if string(raw) == "403" {
		httpapi.WriteError(w, 403)
		return nil, false
	}
	var policies []httpapi.StoreCommissionPolicy
	if json.Unmarshal(raw, &policies) != nil || policies == nil {
		httpapi.WriteError(w, 503)
		return nil, false
	}
	seen := make(map[int64]bool, len(policies))
	for _, p := range policies {
		if !validCommissionPolicy(p) || seen[p.StoreId] {
			httpapi.WriteError(w, 503)
			return nil, false
		}
		seen[p.StoreId] = true
	}
	return policies, true
}

func commissionPolicyResponse(w http.ResponseWriter, raw []byte, err error, storeID int64, bps int32, revision int64) {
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
	var policy httpapi.StoreCommissionPolicy
	if json.Unmarshal(raw, &policy) != nil || !validCommissionPolicy(policy) || !policy.CanManage ||
		policy.StoreId != storeID || policy.CommissionBps != bps ||
		(policy.Revision != revision && (revision == 9007199254740991 || policy.Revision != revision+1)) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, policy)
}

func (a Finance) ListOperatorStoreCommissionPolicies(w http.ResponseWriter, r *http.Request) {
	policies, ok := a.readStoreCommissionPolicies(w, r)
	if !ok {
		return
	}
	httpapi.WriteJSON(w, 200, policies)
}

func (a Finance) SetStoreCommissionPolicy(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 4096, "commissionBps", "revision", "requestId")
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	bps, bpsOK := httpapi.ParseStrictInt32(fields["commissionBps"], 0, 5000)
	revision, revisionOK := httpapi.ParseStrictInt64(fields["revision"], 0, 9007199254740991)
	request, requestOK := fields["requestId"].(string)
	requestID, idOK := httpapi.ParseCanonicalUUID(request)
	if !bpsOK || !revisionOK || !requestOK || !idOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.SetStoreCommissionPolicy(r.Context(), financequeries.SetStoreCommissionPolicyParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetStore: id, Bps: bps,
		ExpectedRevision: revision, RequestID: pgtype.UUID{Bytes: requestID, Valid: true},
	})
	commissionPolicyResponse(w, raw, err, id, bps, revision)
}
