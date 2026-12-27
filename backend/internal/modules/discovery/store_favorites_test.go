package discovery

import "testing"

func TestFavoriteSelection(t *testing.T) {
	for _, value := range []string{"", "01", "1,1", "1,", "-1", "9007199254740992"} {
		if _, _, ok := favoriteSelection(value); ok {
			t.Errorf("accepted invalid selection %q", value)
		}
	}
	ids, selected, ok := favoriteSelection("7,12")
	if !ok || len(ids) != 2 || ids[0] != 7 || ids[1] != 12 || !selected[7] || !selected[12] {
		t.Fatalf("unexpected selection %v, %v, %v", ids, selected, ok)
	}
}
