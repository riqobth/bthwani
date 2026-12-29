package catalog

import "testing"

func TestProductContentValidation(t *testing.T) {
	valid := map[string]any{"nameEn": "Coffee", "descriptionAr": "قهوة\nمحلية", "descriptionEn": "Local coffee"}
	if _, ok := parseProductContent(valid, false); !ok {
		t.Fatal("valid content rejected")
	}
	for _, bad := range []map[string]any{
		{"nameEn": " Coffee", "descriptionAr": "", "descriptionEn": ""},
		{"nameEn": "Coffee\nbeans", "descriptionAr": "", "descriptionEn": ""},
		{"nameEn": "Coffee", "descriptionAr": "bad\ttext", "descriptionEn": ""},
		{"nameEn": "Coffee", "descriptionAr": "", "descriptionEn": "", "extra": ""},
		{"nameEn": "Coffee", "descriptionAr": ""},
	} {
		if _, ok := parseProductContent(bad, false); ok {
			t.Fatalf("invalid content accepted: %#v", bad)
		}
	}
}
