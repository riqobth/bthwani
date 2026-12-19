package fulfillment

import (
	"reflect"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestPrioritizeCaptainTasks(t *testing.T) {
	short, long := int32(12), int32(60)
	tasks := []httpapi.CaptainTask{
		{OrderId: 8, Stage: "offered", OfferSeconds: &long},
		{OrderId: 4, Stage: "assigned"},
		{OrderId: 2, Stage: "picked_up"},
		{OrderId: 7, Stage: "offered", OfferSeconds: &short},
		{OrderId: 3, Stage: "authorized"},
		{OrderId: 1, Stage: "authorized"},
	}
	prioritizeCaptainTasks(tasks)
	ids := make([]int64, 0, len(tasks))
	for _, task := range tasks {
		ids = append(ids, task.OrderId)
	}
	if !reflect.DeepEqual(ids, []int64{2, 1, 3, 4, 7, 8}) {
		t.Fatalf("unexpected priority %v", ids)
	}
}
