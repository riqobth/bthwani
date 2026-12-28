package httpapi

import (
	"encoding/hex"
	"strings"
)

// ValidProductReportSnapshot checks the shared catalogue identity projection.
func ValidProductReportSnapshot(s ProductReportSnapshot) bool {
	return ValidSafeID(s.OfferId) && ValidSafeID(s.StoreId) && ValidSafeID(s.ProductId) &&
		(s.ScopeStoreId == nil || *s.ScopeStoreId == s.StoreId) && ValidSafeID(s.VariantId) && ValidSafeID(s.ProductRevision) && ValidSafeID(s.OfferRevision) &&
		s.Title != "" && s.Label != "" && s.Unit != "" && ValidTextField(s.Title, 120) && ValidTextField(s.Label, 120) && ValidTextField(s.Unit, 40)
}

func ValidProductReportVersion(s string) bool {
	if len(s) != 64 || strings.ToLower(s) != s {
		return false
	}
	_, err := hex.DecodeString(s)
	return err == nil
}
