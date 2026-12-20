package commerce

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestOperatorOrderMonitorAuthorizationAndFilters(t *testing.T) {
	for _, status := range []int{401, 403} {
		a := Commerce{requireOperator: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, status)
			return uuid.Nil, false
		}}
		w := httptest.NewRecorder()
		a.ListOperatorOrderMonitor(w, httptest.NewRequest("GET", "/operator/orders/monitor", nil), httpapi.ListOperatorOrderMonitorParams{})
		if w.Code != status {
			t.Fatalf("expected %d got %d", status, w.Code)
		}
	}
	for _, query := range []string{"before=0", "before=01", "orderId=-1", "storeId=9007199254740992", "status=ready&status=pending", "stage=unknown", "unexpected=1"} {
		p := httpapi.ListOperatorOrderMonitorParams{}
		if query == "stage=unknown" {
			s := httpapi.ListOperatorOrderMonitorParamsStage("unknown")
			p.Stage = &s
		}
		if _, ok := monitorFilters(httptest.NewRequest("GET", "/operator/orders/monitor?"+query, nil), p); ok {
			t.Errorf("accepted %s", query)
		}
	}
	id := int64(42)
	status := httpapi.ListOperatorOrderMonitorParamsStatusReady
	stage := httpapi.ListOperatorOrderMonitorParamsStageAll
	filters, ok := monitorFilters(httptest.NewRequest("GET", "/operator/orders/monitor?orderId=42&status=ready&stage=all", nil),
		httpapi.ListOperatorOrderMonitorParams{OrderId: &id, Status: &status, Stage: &stage})
	if !ok || filters.OrderID.Int64 != 42 || filters.OrderStatus.String != "ready" || filters.DeliveryStage.String != "all" {
		t.Fatal("valid filters not preserved")
	}
}
