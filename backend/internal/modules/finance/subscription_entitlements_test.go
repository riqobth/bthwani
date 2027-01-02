package finance

import (
	"testing"
)

func TestValidSubscriptionHelpers(t *testing.T) {
	if code, ok := validSubscriptionPlanCode("  merchant_pro-1 "); !ok || code != "merchant_pro-1" {
		t.Fatalf("expected valid normalized plan code, got %q %v", code, ok)
	}
	if _, ok := validSubscriptionPlanCode("INVALID CODE!"); ok {
		t.Fatal("expected invalid plan code to be rejected")
	}
	if !validSubscriptionCurrency("YER") || !validSubscriptionCurrency("YER-SANAA") || !validSubscriptionCurrency("YER-ADEN") ||
		validSubscriptionCurrency("yer") || validSubscriptionCurrency("yer-sanaa") || validSubscriptionCurrency("YER-FOO") || validSubscriptionCurrency("YE") {
		t.Fatal("currency validation mismatch")
	}
	if label, ok := validSubscriptionLabel("  فشل تحصيل الفاتورة ", 3, 240); !ok || label != "فشل تحصيل الفاتورة" {
		t.Fatalf("expected valid label, got %q %v", label, ok)
	}
	if _, ok := validSubscriptionLabel("ab\n", 3, 240); ok {
		t.Fatal("expected control character label to be rejected")
	}
}
