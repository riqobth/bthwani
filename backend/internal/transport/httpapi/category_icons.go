package httpapi

import (
	"regexp"
	"strings"
)

var categoryIconImage = regexp.MustCompile(`^image:[0-9a-f]{64}$`)

func CategoryIconDigest(icon string) (string, bool) {
	if !categoryIconImage.MatchString(icon) {
		return "", false
	}
	return strings.TrimPrefix(icon, "image:"), true
}

func ValidProductCategoryIcon(icon string) bool {
	_, uploaded := CategoryIconDigest(icon)
	return ProductCategoryIcon(icon).Valid() || uploaded
}

func ValidDiscoveryCategoryIcon(icon string) bool {
	_, uploaded := CategoryIconDigest(icon)
	return DiscoveryCategoryIcon(icon).Valid() || uploaded
}
