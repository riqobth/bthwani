package commerce

import (
	"encoding/json"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestDecodeDeliveryCoordination(t *testing.T) {
	for _, tc := range []struct {
		body string
		ok   bool
	}{
		{`{"requestId":"a","expectedRevision":"1","proposalId":"b","confirmed":true}`, true},
		{`{"requestId":"a","expectedRevision":"1","proposalId":"b","confirmed":true,"note":"confirmed"}`, true},
		{`{"requestId":"a","expectedRevision":"1","proposalId":"b","confirmed":true,"note":null}`, true},
		{`{"requestId":"a","expectedRevision":"1","proposalId":"b","confirmed":true,"note":"x","extra":1}`, false},
		{`{"requestId":"a","expectedRevision":"1","proposalId":"b","confirmed":true,"note":"x","note":"y"}`, false},
	} {
		if _, ok := decodeDeliveryCoordination(strings.NewReader(tc.body)); ok != tc.ok {
			t.Errorf("decode %s: got %v, want %v", tc.body, ok, tc.ok)
		}
	}
}

func TestDeliveryRescheduleResponseValidation(t *testing.T) {
	valid := map[string]any{
		"proposalId":                   "11111111-1111-4111-8111-111111111111",
		"orderId":                      7,
		"expectedRevision":             "4",
		"originalWindowStart":          "2026-12-30T10:00:00Z",
		"originalWindowEnd":            "2026-12-30T11:00:00Z",
		"proposedWindowStart":          "2026-12-30T13:00:00Z",
		"proposedWindowEnd":            "2026-12-30T14:00:00Z",
		"feeDeltaMinor":                500,
		"currency":                     "SAR",
		"reason":                       "تأخر بسبب الازدحام",
		"requiresDeliveryCoordination": true,
		"deliveryCoordinated":          true,
		"coordinationNote":             "وافق المندوب",
		"rejectionPath":                nil,
		"resultRevision":               nil,
		"state":                        "pending",
	}
	copyValue := func() map[string]any {
		b, _ := json.Marshal(valid)
		var v map[string]any
		_ = json.Unmarshal(b, &v)
		return v
	}
	tests := []struct {
		name string
		edit func(map[string]any)
		want int
	}{
		{"valid pending", func(v map[string]any) {}, 200},
		{"valid negative fee delta", func(v map[string]any) { v["feeDeltaMinor"] = -200 }, 200},
		{"valid accepted", func(v map[string]any) { v["state"] = "accepted"; v["resultRevision"] = "5" }, 200},
		{"valid rejected cancellation policy", func(v map[string]any) {
			v["state"] = "rejected"
			v["resultRevision"] = "4"
			v["rejectionPath"] = "cancellation_policy"
		}, 200},
		{"valid rejected support review", func(v map[string]any) {
			v["state"] = "rejected"
			v["resultRevision"] = "4"
			v["rejectionPath"] = "support_review"
		}, 200},
		{"wrong order id", func(v map[string]any) { v["orderId"] = 8 }, 503},
		{"inverted proposed window", func(v map[string]any) {
			v["proposedWindowStart"] = "2026-12-30T15:00:00Z"
			v["proposedWindowEnd"] = "2026-12-30T14:00:00Z"
		}, 503},
		{"mismatched original window pair", func(v map[string]any) { v["originalWindowEnd"] = nil }, 503},
		{"missing rejection path when rejected", func(v map[string]any) {
			v["state"] = "rejected"
			v["resultRevision"] = "4"
		}, 503},
		{"bad rejection path", func(v map[string]any) {
			v["state"] = "rejected"
			v["resultRevision"] = "4"
			v["rejectionPath"] = "auto_fee"
		}, 503},
		{"accepted wrong revision", func(v map[string]any) {
			v["state"] = "accepted"
			v["resultRevision"] = "6"
		}, 503},
		{"bad revision format", func(v map[string]any) { v["expectedRevision"] = "04" }, 503},
		{"bad currency", func(v map[string]any) { v["currency"] = "sar" }, 503},
		{"missing field", func(v map[string]any) { delete(v, "feeDeltaMinor") }, 503},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			v := copyValue()
			tc.edit(v)
			raw, _ := json.Marshal(v)
			w := httptest.NewRecorder()
			writeDeliveryReschedule(w, raw, nil, 7, false)
			if w.Code != tc.want || w.Header().Get("Cache-Control") != "no-store" {
				t.Fatalf("got %d, want %d (body: %s)", w.Code, tc.want, w.Body.String())
			}
		})
	}
}

func TestDeliveryRescheduleNullAndErrors(t *testing.T) {
	w := httptest.NewRecorder()
	writeDeliveryReschedule(w, []byte("null"), nil, 7, true)
	if w.Code != 200 || w.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("expected 200 for allowed null, got %d", w.Code)
	}
	w = httptest.NewRecorder()
	writeDeliveryReschedule(w, []byte("409"), nil, 7, false)
	if w.Code != 409 {
		t.Fatalf("expected 409, got %d", w.Code)
	}
	w = httptest.NewRecorder()
	writeDeliveryReschedule(w, []byte("404"), nil, 7, false)
	if w.Code != 404 {
		t.Fatalf("expected 404, got %d", w.Code)
	}
}

func TestParseSignedMinor(t *testing.T) {
	for _, v := range []any{json.Number("0"), json.Number("500"), json.Number("-250"), float64(100), float64(-100)} {
		if _, ok := parseSignedMinor(v); !ok {
			t.Fatalf("rejected valid signed minor %v", v)
		}
	}
	for _, v := range []any{"100", 12.5, json.Number("9007199254740992"), nil} {
		if _, ok := parseSignedMinor(v); ok {
			t.Fatalf("accepted invalid signed minor %v", v)
		}
	}
}
