package geography

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestDecodeCustomerAddressInputs(t *testing.T) {
	validCreate := `{"label":"المنزل","serviceAreaId":3,"address":"شارع حدة مبنى 4","recipientName":"علي صالح","isDefault":true}`
	in, ok := decodeCreateCustomerAddress(strings.NewReader(validCreate))
	if !ok || in.Label != "المنزل" || in.ServiceAreaId != 3 || !in.IsDefault {
		t.Fatalf("expected valid create decode, got ok=%v in=%+v", ok, in)
	}

	for _, bad := range []string{
		`{"label":"","serviceAreaId":3,"address":"شارع حدة","recipientName":"علي","isDefault":true}`,
		`{"label":" المنزل","serviceAreaId":3,"address":"شارع حدة","recipientName":"علي","isDefault":true}`,
		`{"label":"المنزل","serviceAreaId":0,"address":"شارع حدة","recipientName":"علي","isDefault":true}`,
		`{"label":"المنزل","serviceAreaId":3,"address":"شارع حدة","recipientName":"علي","isDefault":"yes"}`,
		`{"label":"المنزل","serviceAreaId":3,"address":"شارع حدة","recipientName":"علي","isDefault":true,"extra":1}`,
	} {
		if _, ok := decodeCreateCustomerAddress(strings.NewReader(bad)); ok {
			t.Errorf("expected create decode failure for %s", bad)
		}
	}

	validUpdate := `{"label":"العمل","serviceAreaId":5,"address":"خورمكسر","recipientName":"منى","isDefault":false,"revision":"2"}`
	upd, rev, _, ok := decodeUpdateCustomerAddress(strings.NewReader(validUpdate))
	if !ok || rev != 2 || upd.Label != "العمل" || upd.Revision != "2" {
		t.Fatalf("expected valid update decode, got ok=%v rev=%d upd=%+v", ok, rev, upd)
	}
	if _, _, _, ok := decodeUpdateCustomerAddress(strings.NewReader(strings.Replace(validUpdate, `"2"`, `"0"`, 1))); ok {
		t.Fatal("expected update decode failure for revision 0")
	}
}

func TestDecodeAddressPin(t *testing.T) {
	for _, tc := range []struct {
		fields string
		valid  bool
	}{
		{`{}`, true},
		{`{"latitude":null,"longitude":null}`, true},
		{`{"latitude":-90,"longitude":180}`, true},
		{`{"latitude":15.1234567,"longitude":44}`, true},
		{`{"latitude":15}`, false},
		{`{"latitude":null,"longitude":44}`, false},
		{`{"latitude":91,"longitude":44}`, false},
		{`{"latitude":15,"longitude":181}`, false},
		{`{"latitude":"15","longitude":44}`, false},
	} {
		fields, ok := httpapi.DecodeObjectFieldsWithOptionalNullable(strings.NewReader(tc.fields), 1024, nil,
			[]string{"latitude", "longitude"}, []string{"latitude", "longitude"})
		if !ok {
			t.Fatal(tc.fields)
		}
		_, _, _, valid := decodeAddressPin(fields)
		if valid != tc.valid {
			t.Errorf("%s: valid=%v", tc.fields, valid)
		}
	}
}

func TestAddressHandlerGuards(t *testing.T) {
	unlinked := New(nil,
		func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, http.StatusForbidden)
			return uuid.Nil, false
		},
		func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, http.StatusForbidden)
			return uuid.Nil, false
		},
	)
	w := httptest.NewRecorder()
	unlinked.ListCustomerAddresses(w, httptest.NewRequest(http.MethodGet, "/me/addresses", nil))
	if w.Code != http.StatusForbidden {
		t.Fatalf("ListCustomerAddresses unlinked status = %d, want 403", w.Code)
	}

	linked := New(nil,
		func(w http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			httpapi.WriteError(w, http.StatusForbidden)
			return uuid.Nil, false
		},
		func(_ http.ResponseWriter, _ *http.Request) (uuid.UUID, bool) {
			return uuid.MustParse("10000000-0000-4000-8000-000000000001"), true
		},
	)
	w = httptest.NewRecorder()
	linked.DeleteCustomerAddress(w, httptest.NewRequest(http.MethodDelete, "/me/addresses/1?revision=0", nil), 1, httpapi.DeleteCustomerAddressParams{Revision: "0"})
	if w.Code != http.StatusBadRequest {
		t.Fatalf("DeleteCustomerAddress bad revision status = %d, want 400", w.Code)
	}
	w = httptest.NewRecorder()
	linked.UpdateCustomerAddress(w, httptest.NewRequest(http.MethodPut, "/me/addresses/0", strings.NewReader(`{}`)), 0)
	if w.Code != http.StatusBadRequest {
		t.Fatalf("UpdateCustomerAddress bad id status = %d, want 400", w.Code)
	}
}
