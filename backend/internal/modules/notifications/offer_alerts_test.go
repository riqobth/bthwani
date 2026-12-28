package notifications

import (
	"errors"
	"net/http/httptest"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestValidOfferAlert(t *testing.T) {
	base := httpapi.OfferAlert{ItemId: 8, StoreId: 4, Title: "Rice", Subscribed: true}
	if !validOfferAlert(base) {
		t.Fatal("valid subscription rejected")
	}
	for _, change := range []func(*httpapi.OfferAlert){
		func(a *httpapi.OfferAlert) { a.ItemId = 0 },
		func(a *httpapi.OfferAlert) { a.StoreId = 0 },
		func(a *httpapi.OfferAlert) { a.Title = " " },
		func(a *httpapi.OfferAlert) { a.Subscribed = false; a.Notified = true },
		func(a *httpapi.OfferAlert) { a.Read = true },
	} {
		value := base
		change(&value)
		if validOfferAlert(value) {
			t.Fatalf("invalid alert accepted: %+v", value)
		}
	}
}

func TestOfferAlertResponseFailures(t *testing.T) {
	for _, tc := range []struct {
		raw  string
		err  error
		want int
	}{
		{"404", nil, 404}, {"409", nil, 409}, {"{}", nil, 503}, {"", errors.New("unavailable"), 503},
	} {
		recorder := httptest.NewRecorder()
		writeNotificationResult(recorder, []byte(tc.raw), tc.err, func([]byte) bool { return false })
		if recorder.Code != tc.want || recorder.Header().Get("Cache-Control") != "no-store" {
			t.Fatalf("got %d %q", recorder.Code, recorder.Header().Get("Cache-Control"))
		}
	}
}
