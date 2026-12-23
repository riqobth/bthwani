package httpapi

import "regexp"

var storeAppearanceColor = regexp.MustCompile(`^#[0-9A-F]{6}$`)

// DecodeStoreAppearance validates the same bounded value used by both publication owners.
func DecodeStoreAppearance(v any) (StoreAppearance, bool) {
	var out StoreAppearance
	obj, ok := v.(map[string]any)
	if !ok || (len(obj) != 2 && len(obj) != 3) {
		return out, false
	}
	template, tok := obj["template"].(string)
	accent, aok := obj["accent"].(string)
	if !tok || !aok || !StoreAppearanceTemplate(template).Valid() || !storeAppearanceColor.MatchString(accent) {
		return out, false
	}
	out.Template = StoreAppearanceTemplate(template)
	out.Accent = accent
	if raw, exists := obj["sections"]; exists {
		values, ok := raw.([]any)
		if !ok || len(values) != 2 {
			return StoreAppearance{}, false
		}
		sections := make([]StoreAppearanceSections, 0, 2)
		for _, value := range values {
			name, ok := value.(string)
			if !ok || !StoreAppearanceSections(name).Valid() {
				return StoreAppearance{}, false
			}
			sections = append(sections, StoreAppearanceSections(name))
		}
		if sections[0] == sections[1] {
			return StoreAppearance{}, false
		}
		out.Sections = &sections
	} else if len(obj) != 2 {
		return StoreAppearance{}, false
	}
	return out, true
}
