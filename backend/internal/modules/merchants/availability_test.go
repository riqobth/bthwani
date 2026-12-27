package merchants

import (
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDecodeSetStoreAvailability(t *testing.T) {
	validPause := `{"acceptingOrders":false,"pauseReason":"جرد المخزون","pickupEnabled":true,"deliveryEnabled":false,"revision":"1"}`
	got, rev, ok := decodeSetStoreAvailability(strings.NewReader(validPause))
	if !ok || rev != 1 || got.AcceptingOrders || got.PauseReason != "جرد المخزون" || !got.PickupEnabled || got.DeliveryEnabled || got.Revision != "1" {
		t.Fatalf("unexpected pause decode result: ok=%v rev=%d got=%+v", ok, rev, got)
	}

	validOpen := `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":false,"deliveryEnabled":true,"revision":"2"}`
	got, rev, ok = decodeSetStoreAvailability(strings.NewReader(validOpen))
	if !ok || rev != 2 || !got.AcceptingOrders || got.PauseReason != "" || got.PickupEnabled || !got.DeliveryEnabled {
		t.Fatalf("unexpected open decode result: ok=%v rev=%d got=%+v", ok, rev, got)
	}
	weekly := `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"3","scheduleEnabled":true,"weeklyHours":[[{"opensAt":"22:00","closesAt":"02:00"}],[],[],[],[],[],[]]}`
	got, rev, ok = decodeSetStoreAvailability(strings.NewReader(weekly))
	if !ok || rev != 3 || got.ScheduleEnabled == nil || !*got.ScheduleEnabled || got.WeeklyHours == nil || len(*got.WeeklyHours) != 7 {
		t.Fatalf("unexpected weekly hours decode: ok=%v rev=%d got=%+v", ok, rev, got)
	}
	closures := `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"4","closedDates":["2027-01-02","2026-12-30"]}`
	got, rev, ok = decodeSetStoreAvailability(strings.NewReader(closures))
	if !ok || rev != 4 || got.ClosedDates == nil || len(*got.ClosedDates) != 2 || (*got.ClosedDates)[0] != "2026-12-30" || (*got.ClosedDates)[1] != "2027-01-02" {
		t.Fatalf("unexpected closure dates decode: ok=%v rev=%d got=%+v", ok, rev, got)
	}
	areas := `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"5","serviceAreaIds":[9,3]}`
	got, rev, ok = decodeSetStoreAvailability(strings.NewReader(areas))
	if !ok || rev != 5 || got.ServiceAreaIds == nil || len(*got.ServiceAreaIds) != 2 || (*got.ServiceAreaIds)[0] != 3 || (*got.ServiceAreaIds)[1] != 9 {
		t.Fatalf("unexpected service area IDs decode: ok=%v rev=%d got=%+v", ok, rev, got)
	}
	clearedAreas := `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"6","serviceAreaIds":[]}`
	got, rev, ok = decodeSetStoreAvailability(strings.NewReader(clearedAreas))
	if !ok || rev != 6 || got.ServiceAreaIds == nil || *got.ServiceAreaIds == nil || len(*got.ServiceAreaIds) != 0 {
		t.Fatalf("unexpected empty service area IDs decode: ok=%v rev=%d got=%+v", ok, rev, got)
	}
	cityPolicy := `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"7","platformCityId":12,"outsidePlatformHoursPolicy":"all_orders"}`
	got, _, ok = decodeSetStoreAvailability(strings.NewReader(cityPolicy))
	if !ok || got.PlatformCityId == nil || *got.PlatformCityId != 12 || got.OutsidePlatformHoursPolicy == nil || *got.OutsidePlatformHoursPolicy != "all_orders" {
		t.Fatalf("unexpected city policy decode: ok=%v got=%+v", ok, got)
	}

	cases := []struct {
		name string
		body string
	}{
		{"invalid city", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1","platformCityId":0}`},
		{"invalid city policy", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1","outsidePlatformHoursPolicy":"unknown"}`},
		{"both service methods disabled", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":false,"deliveryEnabled":false,"revision":"1"}`},
		{"non-boolean pickupEnabled", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":"true","deliveryEnabled":true,"revision":"1"}`},
		{"non-boolean deliveryEnabled", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":1,"revision":"1"}`},
		{"missing service methods", `{"acceptingOrders":true,"pauseReason":"","revision":"1"}`},
		{"reason when accepting", `{"acceptingOrders":true,"pauseReason":"مغلق","pickupEnabled":true,"deliveryEnabled":true,"revision":"1"}`},
		{"leading space in reason", `{"acceptingOrders":false,"pauseReason":" مغلق","pickupEnabled":true,"deliveryEnabled":true,"revision":"1"}`},
		{"trailing space in reason", `{"acceptingOrders":false,"pauseReason":"مغلق ","pickupEnabled":true,"deliveryEnabled":true,"revision":"1"}`},
		{"control char in reason", `{"acceptingOrders":false,"pauseReason":"مغلق\nالآن","pickupEnabled":true,"deliveryEnabled":true,"revision":"1"}`},
		{"too long reason", `{"acceptingOrders":false,"pauseReason":"` + strings.Repeat("أ", 201) + `","pickupEnabled":true,"deliveryEnabled":true,"revision":"1"}`},
		{"non-boolean acceptingOrders", `{"acceptingOrders":"false","pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1"}`},
		{"zero revision", `{"acceptingOrders":false,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"0"}`},
		{"leading zero revision", `{"acceptingOrders":false,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"01"}`},
		{"numeric revision", `{"acceptingOrders":false,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":1}`},
		{"extra field", `{"acceptingOrders":false,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1","extra":1}`},
		{"missing field", `{"acceptingOrders":false,"pickupEnabled":true,"deliveryEnabled":true,"revision":"1"}`},
		{"schedule enabled without hours", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1","scheduleEnabled":true}`},
		{"hours without schedule state", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1","weeklyHours":[[],[],[],[],[],[],[]]}`},
		{"overlapping weekly intervals", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1","scheduleEnabled":true,"weeklyHours":[[{"opensAt":"09:00","closesAt":"12:00"},{"opensAt":"11:00","closesAt":"13:00"}],[],[],[],[],[],[]]}`},
		{"unrecognized weekly time", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1","scheduleEnabled":true,"weeklyHours":[[{"opensAt":"9:00","closesAt":"17:00"}],[],[],[],[],[],[]]}`},
		{"impossible closure date", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1","closedDates":["2027-02-29"]}`},
		{"duplicate closure date", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1","closedDates":["2027-02-28","2027-02-28"]}`},
		{"non-string closure date", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1","closedDates":[20270228]}`},
		{"duplicate service area ID", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1","serviceAreaIds":[1,1]}`},
		{"zero service area ID", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1","serviceAreaIds":[0]}`},
		{"float service area ID", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1","serviceAreaIds":[1.5]}`},
		{"string service area ID", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1","serviceAreaIds":["1"]}`},
		{"oversized service area IDs", `{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"1","serviceAreaIds":[` + func() string {
			parts := make([]string, 201)
			for i := range parts {
				parts[i] = strconv.Itoa(i + 1)
			}
			return strings.Join(parts, ",")
		}() + `]}`},
	}
	for _, tc := range cases {
		if _, _, ok := decodeSetStoreAvailability(strings.NewReader(tc.body)); ok {
			t.Errorf("%s: expected decode failure, got ok=true", tc.name)
		}
	}
}

func TestScheduleClosureDateBounds(t *testing.T) {
	if !validScheduleClosureDates([]string{"2024-02-29", "2027-01-01"}) {
		t.Fatal("sorted canonical leap-day closures should be valid")
	}
	if validScheduleClosureDates([]string{"2027-01-01", "2026-12-31"}) {
		t.Fatal("closure dates must be returned in canonical ascending order")
	}
	if validScheduleClosureDates([]string{"0000-01-01"}) {
		t.Fatal("year zero is outside the supported date range")
	}
	tooMany := make([]string, 367)
	for i := range tooMany {
		tooMany[i] = "2027-01-01"
	}
	if validScheduleClosureDates(tooMany) {
		t.Fatal("more than 366 closure dates should be rejected")
	}
}

func TestWeeklyHoursOvernightAndBounds(t *testing.T) {
	if !validWeeklyHours(httpapi.WeeklyHours{{{OpensAt: "22:00", ClosesAt: "02:00"}}, {{OpensAt: "02:00", ClosesAt: "24:00"}}, {}, {}, {}, {}, {}}) {
		t.Fatal("adjacent overnight and next-day periods should be valid")
	}
	if validWeeklyHours(httpapi.WeeklyHours{{{OpensAt: "22:00", ClosesAt: "02:00"}}, {{OpensAt: "01:00", ClosesAt: "03:00"}}, {}, {}, {}, {}, {}}) {
		t.Fatal("overnight overlap should be rejected")
	}
	if validWeeklyHours(httpapi.WeeklyHours{{{OpensAt: "00:00", ClosesAt: "00:00"}}, {}, {}, {}, {}, {}, {}}) {
		t.Fatal("equal opening and closing times should be rejected")
	}
	tooMany := httpapi.WeeklyHours{make([]httpapi.WeeklyHoursPeriod, 9), {}, {}, {}, {}, {}, {}}
	if validWeeklyHours(tooMany) {
		t.Fatal("more than eight daily periods should be rejected")
	}
}

func TestStoreAvailabilityHandlerGuards(t *testing.T) {
	subject := uuid.MustParse("11111111-1111-4111-8111-111111111111")

	unauth := Merchants{
		requireSubject: func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, http.StatusUnauthorized)
			return uuid.Nil, false
		},
	}
	w := httptest.NewRecorder()
	unauth.GetStoreAvailability(w, httptest.NewRequest(http.MethodGet, "/stores/1/availability", nil), 1, httpapi.GetStoreAvailabilityParams{})
	if w.Code != http.StatusUnauthorized {
		t.Fatalf("GetStoreAvailability unauthenticated status = %d, want 401", w.Code)
	}
	w = httptest.NewRecorder()
	unauth.SetStoreAvailability(w, httptest.NewRequest(http.MethodPut, "/stores/1/availability", nil), 1, httpapi.SetStoreAvailabilityParams{})
	if w.Code != http.StatusUnauthorized {
		t.Fatalf("SetStoreAvailability unauthenticated status = %d, want 401", w.Code)
	}

	unlinked := Merchants{
		requireSubject: func(_ http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			return subject, true
		},
		requireLinkedPersonID: func(w http.ResponseWriter, _ *http.Request, _ uuid.UUID) (int64, bool) {
			httpapi.WriteError(w, http.StatusForbidden)
			return 0, false
		},
	}

	for _, badID := range []int64{0, 9007199254740992} {
		w = httptest.NewRecorder()
		unlinked.GetStoreAvailability(w, httptest.NewRequest(http.MethodGet, "/stores/0/availability", nil), badID, httpapi.GetStoreAvailabilityParams{})
		if w.Code != http.StatusBadRequest {
			t.Fatalf("GetStoreAvailability badID %d status = %d, want 400", badID, w.Code)
		}
		w = httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPut, "/stores/0/availability", strings.NewReader(`{"acceptingOrders":false,"pauseReason":"","revision":"1"}`))
		req.Header.Set("Content-Type", "application/json")
		unlinked.SetStoreAvailability(w, req, badID, httpapi.SetStoreAvailabilityParams{})
		if w.Code != http.StatusBadRequest {
			t.Fatalf("SetStoreAvailability badID %d status = %d, want 400", badID, w.Code)
		}
	}

	w = httptest.NewRecorder()
	unlinked.SetStoreAvailability(w, httptest.NewRequest(http.MethodPut, "/stores/1/availability", strings.NewReader(`{}`)), 1, httpapi.SetStoreAvailabilityParams{})
	if w.Code != http.StatusBadRequest {
		t.Fatalf("SetStoreAvailability missing content-type status = %d, want 400", w.Code)
	}

	w = httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodPut, "/stores/1/availability", strings.NewReader(`{"acceptingOrders":true,"pauseReason":"bad","revision":"1"}`))
	req.Header.Set("Content-Type", "application/json")
	unlinked.SetStoreAvailability(w, req, 1, httpapi.SetStoreAvailabilityParams{})
	if w.Code != http.StatusBadRequest {
		t.Fatalf("SetStoreAvailability invalid body status = %d, want 400", w.Code)
	}

	w = httptest.NewRecorder()
	unlinked.GetStoreAvailability(w, httptest.NewRequest(http.MethodGet, "/stores/1/availability", nil), 1, httpapi.GetStoreAvailabilityParams{})
	if w.Code != http.StatusForbidden {
		t.Fatalf("GetStoreAvailability unlinked status = %d, want 403", w.Code)
	}

	w = httptest.NewRecorder()
	req = httptest.NewRequest(http.MethodPut, "/stores/1/availability", strings.NewReader(`{"acceptingOrders":false,"pauseReason":"جرد","pickupEnabled":true,"deliveryEnabled":true,"revision":"1"}`))
	req.Header.Set("Content-Type", "application/json")
	unlinked.SetStoreAvailability(w, req, 1, httpapi.SetStoreAvailabilityParams{})
	if w.Code != http.StatusForbidden {
		t.Fatalf("SetStoreAvailability unlinked status = %d, want 403", w.Code)
	}
}

func TestServiceAreasFromJSON(t *testing.T) {
	areas, ok := serviceAreasFromJSON([]byte(`[{"cityId":1,"countryCode":"YE","cityName":"عدن","serviceAreaId":2,"serviceAreaName":"المعلا"}]`))
	if !ok || len(areas) != 1 || areas[0].ServiceAreaId != 2 || areas[0].ServiceAreaName != "المعلا" {
		t.Fatalf("expected valid serviceAreasFromJSON, got ok=%v areas=%+v", ok, areas)
	}
	empty, ok := serviceAreasFromJSON([]byte(`[]`))
	if !ok || empty == nil || len(empty) != 0 {
		t.Fatalf("expected empty non-nil serviceAreasFromJSON, got ok=%v empty=%+v", ok, empty)
	}
	for _, bad := range []string{
		`null`,
		`[{"cityId":0,"countryCode":"YE","cityName":"عدن","serviceAreaId":2,"serviceAreaName":"المعلا"}]`,
		`[{"cityId":1,"countryCode":"ye","cityName":"عدن","serviceAreaId":2,"serviceAreaName":"المعلا"}]`,
		`[{"cityId":1,"countryCode":"YE","cityName":" عدن","serviceAreaId":2,"serviceAreaName":"المعلا"}]`,
		`[{"cityId":1,"countryCode":"YE","cityName":"عدن","serviceAreaId":2,"serviceAreaName":""}]`,
	} {
		if _, ok := serviceAreasFromJSON([]byte(bad)); ok {
			t.Errorf("expected serviceAreasFromJSON rejection for %s", bad)
		}
	}
}

func TestDeliverySourcesDecodeAndProjection(t *testing.T) {
	input, rev, ok := decodeSetStoreAvailability(strings.NewReader(
		`{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"3","storeDeliveryEnabled":false,"platformDeliveryEnabled":true}`,
	))
	if !ok || rev != 3 || input.StoreDeliveryEnabled == nil || *input.StoreDeliveryEnabled ||
		input.PlatformDeliveryEnabled == nil || !*input.PlatformDeliveryEnabled {
		t.Fatalf("expected valid delivery sources decode, got ok=%v input=%+v", ok, input)
	}

	for _, bad := range []string{
		`{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"3","storeDeliveryEnabled":"yes"}`,
		`{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"3","platformDeliveryEnabled":1}`,
		`{"acceptingOrders":true,"pauseReason":"","pickupEnabled":true,"deliveryEnabled":true,"revision":"3","storeDeliveryEnabled":false,"platformDeliveryEnabled":false}`,
	} {
		if _, _, ok := decodeSetStoreAvailability(strings.NewReader(bad)); ok {
			t.Errorf("expected delivery sources decode failure for %s", bad)
		}
	}

	if s, p := deliverySourcesProjection(true, false, nil); s != nil || p != nil {
		t.Fatalf("expected nil projection when opt-in omitted, got s=%v p=%v", s, p)
	}
	flag := true
	if s, p := deliverySourcesProjection(true, false, &flag); s == nil || !*s || p == nil || *p {
		t.Fatalf("expected opt-in projection (true, false), got s=%v p=%v", s, p)
	}
}
