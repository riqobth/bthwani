package commerce

import (
	"encoding/json"
	"net/http"
	"time"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Commerce) GetOperatorPlatformAnalytics(w http.ResponseWriter, r *http.Request, params httpapi.GetOperatorPlatformAnalyticsParams) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	if !params.Days.Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.OperatorPlatformAnalytics(r.Context(), int32(params.Days))
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 503)
		return
	}
	var analytics httpapi.OperatorPlatformAnalytics
	if json.Unmarshal(raw, &analytics) != nil ||
		int(analytics.Days) != int(params.Days) ||
		analytics.Until.Sub(analytics.From) != time.Duration(int(params.Days))*24*time.Hour ||
		analytics.DemandHeatmap == nil || len(analytics.DemandHeatmap) > 60 {
		httpapi.WriteError(w, 503)
		return
	}
	for _, cell := range analytics.DemandHeatmap {
		if !httpapi.ValidSafeID(cell.ServiceAreaId) || !cell.TimeSlot.Valid() ||
			cell.OrderCount < 1 || cell.CompletedOrders < 0 || cell.CompletedOrders > cell.OrderCount ||
			cell.CityName == "" || cell.AreaName == "" {
			httpapi.WriteError(w, 503)
			return
		}
	}
	httpapi.WriteJSON(w, 200, analytics)
}
