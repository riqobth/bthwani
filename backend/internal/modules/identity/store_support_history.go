package identity

import (
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/identity/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"net/http"
	"strconv"
)

type storeSupportRequest struct {
	CaseID          int64  `json:"caseId"`
	StoreID         int64  `json:"storeId"`
	SupportPersonID int64  `json:"supportPersonId"`
	RequestedAt     string `json:"requestedAt"`
}
type storeSupportRead struct {
	ID              int64  `json:"id"`
	CaseID          int64  `json:"caseId"`
	SupportPersonID int64  `json:"supportPersonId"`
	RecordedAt      string `json:"recordedAt"`
}
type storeSupportHistory struct {
	Reads  []storeSupportRead `json:"reads"`
	NextID *int64             `json:"nextId"`
}

func (i *Identity) RequestStoreSupportAccess(w http.ResponseWriter, r *http.Request, caseID int64) {
	w.Header().Set("Cache-Control", "no-store")
	s, ok := i.RequireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(caseID) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := i.queries.RequestStoreSupport(r.Context(), queries.RequestStoreSupportParams{Subject: pgtype.UUID{Bytes: s, Valid: true}, TargetCase: caseID})
	writeStoreSupport(w, raw, err, func(v storeSupportRequest) bool {
		return v.CaseID == caseID && httpapi.ValidSafeID(v.StoreID) && httpapi.ValidSafeID(v.SupportPersonID) && v.RequestedAt != ""
	})
}
func (i *Identity) StoreSupportReadHistory(w http.ResponseWriter, r *http.Request, store, grant int64) {
	w.Header().Set("Cache-Control", "no-store")
	s, ok := i.RequireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(store) || !httpapi.ValidSafeID(grant) {
		httpapi.WriteError(w, 400)
		return
	}
	var cursor pgtype.Int8
	if vals, found := r.URL.Query()["beforeId"]; found {
		if len(vals) != 1 {
			httpapi.WriteError(w, 400)
			return
		}
		n, err := strconv.ParseInt(vals[0], 10, 64)
		valid := err == nil && httpapi.ValidSafeID(n) && strconv.FormatInt(n, 10) == vals[0]
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		cursor = pgtype.Int8{Int64: n, Valid: true}
	}
	raw, err := i.queries.StoreSupportHistory(r.Context(), queries.StoreSupportHistoryParams{Subject: pgtype.UUID{Bytes: s, Valid: true}, TargetStore: store, GrantID: grant, BeforeID: cursor})
	writeStoreSupport(w, raw, err, func(v storeSupportHistory) bool {
		if v.Reads == nil || len(v.Reads) > 100 || (v.NextID != nil && !httpapi.ValidSafeID(*v.NextID)) {
			return false
		}
		for _, x := range v.Reads {
			if !httpapi.ValidSafeID(x.ID) || !httpapi.ValidSafeID(x.CaseID) || !httpapi.ValidSafeID(x.SupportPersonID) || x.RecordedAt == "" {
				return false
			}
		}
		return true
	})
}
