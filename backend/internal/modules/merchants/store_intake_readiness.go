package merchants

import (
	"net/http"
	"time"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type storeIntakeReadiness struct {
	StoreID     int64     `json:"storeId"`
	Suspended   bool      `json:"suspended"`
	ContactOnly bool      `json:"contactOnly"`
	Marketplace *bool     `json:"marketplace"`
	Enabled     bool      `json:"enabled"`
	Saleable    bool      `json:"saleable"`
	Orderable   bool      `json:"orderable"`
	AsOf        time.Time `json:"asOf"`
}

func (a Merchants) GetStoreIntakeReadiness(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.branchSubject(w, r, id)
	if !ok {
		return
	}
	if len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OwnerStoreIntakeReadiness(r.Context(), queries.OwnerStoreIntakeReadinessParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id,
	})
	if err == nil && (len(raw) == 0 || string(raw) == "null") {
		httpapi.WriteError(w, 403)
		return
	}
	writeThresholdResult(w, raw, err, []string{"storeId", "suspended", "contactOnly", "marketplace", "enabled", "saleable", "orderable", "asOf"}, map[string]bool{"marketplace": true},
		func(v storeIntakeReadiness) bool {
			return v.StoreID == id && !v.AsOf.IsZero() &&
				(!v.Orderable || v.Saleable && v.Enabled && !v.Suspended && !v.ContactOnly) && (!v.Saleable || v.Enabled)
		})
}
