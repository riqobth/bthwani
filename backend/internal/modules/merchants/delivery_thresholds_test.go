package merchants

import (
	"errors"
	"testing"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestThresholdResponseValidation(t *testing.T) {
	tests := []struct {
		name   string
		body   string
		status int
	}{
		{"unconfigured", `{"storeId":12,"version":0,"platformVersion":0,"allowStoreMinimum":false,"allowStoreFreeThreshold":false,"currency":null,"minimumMinor":null,"freeThresholdMinor":null,"effectiveMinimumMinor":null,"effectiveFreeThresholdMinor":null}`, 200},
		{"permitted", `{"storeId":12,"version":2,"platformVersion":4,"allowStoreMinimum":true,"allowStoreFreeThreshold":true,"currency":"SAR","minimumMinor":0,"freeThresholdMinor":1000,"effectiveMinimumMinor":0,"effectiveFreeThresholdMinor":1000}`, 200},
		{"revoked", `{"storeId":12,"version":2,"platformVersion":5,"allowStoreMinimum":false,"allowStoreFreeThreshold":false,"currency":"SAR","minimumMinor":0,"freeThresholdMinor":1000,"effectiveMinimumMinor":null,"effectiveFreeThresholdMinor":null}`, 200},
		{"permission restored awaiting confirmation", `{"storeId":12,"version":2,"platformVersion":6,"allowStoreMinimum":true,"allowStoreFreeThreshold":true,"currency":"SAR","minimumMinor":0,"freeThresholdMinor":1000,"effectiveMinimumMinor":null,"effectiveFreeThresholdMinor":1000}`, 200},
		{"missing nullable", `{"storeId":12,"version":0,"platformVersion":0,"allowStoreMinimum":false,"allowStoreFreeThreshold":false,"currency":null,"minimumMinor":null,"freeThresholdMinor":null,"effectiveMinimumMinor":null}`, 503},
		{"null permission", `{"storeId":12,"version":0,"platformVersion":0,"allowStoreMinimum":null,"allowStoreFreeThreshold":false,"currency":null,"minimumMinor":null,"freeThresholdMinor":null,"effectiveMinimumMinor":null,"effectiveFreeThresholdMinor":null}`, 503},
		{"wrong store", `{"storeId":13,"version":0,"platformVersion":0,"allowStoreMinimum":false,"allowStoreFreeThreshold":false,"currency":null,"minimumMinor":null,"freeThresholdMinor":null,"effectiveMinimumMinor":null,"effectiveFreeThresholdMinor":null}`, 503},
		{"unapproved effective", `{"storeId":12,"version":2,"platformVersion":5,"allowStoreMinimum":false,"allowStoreFreeThreshold":false,"currency":"SAR","minimumMinor":0,"freeThresholdMinor":1000,"effectiveMinimumMinor":0,"effectiveFreeThresholdMinor":null}`, 503},
		{"different effective", `{"storeId":12,"version":2,"platformVersion":5,"allowStoreMinimum":true,"allowStoreFreeThreshold":true,"currency":"SAR","minimumMinor":0,"freeThresholdMinor":1000,"effectiveMinimumMinor":1,"effectiveFreeThresholdMinor":null}`, 503},
		{"bad currency", `{"storeId":12,"version":2,"platformVersion":5,"allowStoreMinimum":false,"allowStoreFreeThreshold":false,"currency":"sar","minimumMinor":0,"freeThresholdMinor":1000,"effectiveMinimumMinor":null,"effectiveFreeThresholdMinor":null}`, 503},
		{"conflict", "409", 409},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			_, status := decodeThresholdResponse([]byte(tc.body), nil, storeThresholdFields, nullableThresholdFields,
				func(p httpapi.StoreDeliveryThresholds) bool { return validStoreThresholds(p, 12) })
			if status != tc.status {
				t.Fatalf("got %d, want %d", status, tc.status)
			}
		})
	}
	_, status := decodeThresholdResponse([]byte("{}"), errors.New("unavailable"), thresholdPolicyFields, nil, validThresholdPolicy)
	if status != 503 {
		t.Fatalf("database error: got %d", status)
	}
}
