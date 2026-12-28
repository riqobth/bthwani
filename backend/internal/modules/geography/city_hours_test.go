package geography

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
)

func TestSetCityOperatingHoursRejectsInvalidRequestsBeforeWriting(t *testing.T) {
	module := Geography{requireOperator: func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("11111111-1111-4111-8111-111111111111"), true
	}}
	const hours = `[[],[],[],[],[],[],[]]`
	for _, tc := range []struct {
		name, body, media string
	}{
		{"missing schedule flag", `{"weeklyHours":` + hours + `}`, "application/json"},
		{"missing days", `{"scheduleEnabled":true,"weeklyHours":[]}`, "application/json"},
		{"null revision", `{"scheduleEnabled":true,"weeklyHours":` + hours + `,"expectedRevision":null}`, "application/json"},
		{"noncanonical revision", `{"scheduleEnabled":true,"weeklyHours":` + hours + `,"expectedRevision":"01"}`, "application/json"},
		{"duplicate flag", `{"scheduleEnabled":true,"ScheduleEnabled":false,"weeklyHours":` + hours + `}`, "application/json"},
		{"unknown field", `{"scheduleEnabled":true,"weeklyHours":` + hours + `,"extra":1}`, "application/json"},
		{"trailing garbage", `{"scheduleEnabled":true,"weeklyHours":` + hours + `} garbage`, "application/json"},
		{"wrong media", `{"scheduleEnabled":true,"weeklyHours":` + hours + `}`, "text/plain"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			r := httptest.NewRequest(http.MethodPut, "/", strings.NewReader(tc.body))
			r.Header.Set("Content-Type", tc.media)
			w := httptest.NewRecorder()
			module.SetCityOperatingHours(w, r, 1)
			if w.Code != http.StatusBadRequest {
				t.Fatalf("status = %d, want 400", w.Code)
			}
		})
	}
}
