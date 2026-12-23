package catalog

import (
	"sort"
	"strconv"
	"strings"
	"unicode"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"golang.org/x/text/unicode/norm"
)

// Search normalization affects discovery only. It never changes offer identities.
func offerSearchText(s string) string {
	return strings.Map(func(r rune) rune {
		switch {
		case r == '\u0640' || r >= '\u064b' && r <= '\u0652' || r == '\u0670':
			return -1
		case strings.ContainsRune("أإآٱ", r):
			return 'ا'
		case r >= '٠' && r <= '٩':
			return '0' + r - '٠'
		case r >= '۰' && r <= '۹':
			return '0' + r - '۰'
		default:
			return unicode.ToLower(r)
		}
	}, norm.NFC.String(s))
}

// A barcode lookup is exact. Preserve leading zeroes and reject other text.
func publicGTINQuery(query string) (string, bool) {
	code := strings.Map(func(r rune) rune {
		switch {
		case r >= '٠' && r <= '٩':
			return '0' + r - '٠'
		case r >= '۰' && r <= '۹':
			return '0' + r - '۰'
		default:
			return r
		}
	}, strings.TrimSpace(query))
	return code, validGTIN(code)
}

// rankOffers returns only matching published offers, preserving the input on
// an empty query and using the ID as a deterministic tie breaker.
func rankOffers(items []httpapi.PublicCatalogItem, query string) []httpapi.PublicCatalogItem {
	if strings.TrimSpace(query) == "" {
		return items
	}
	normalized := strings.TrimSpace(offerSearchText(query))
	terms := strings.Fields(normalized)
	type match struct {
		item  httpapi.PublicCatalogItem
		score int
	}
	matches := make([]match, 0, len(items))
	if len(terms) == 0 {
		return []httpapi.PublicCatalogItem{}
	}
	for _, item := range items {
		title, unit := offerSearchText(item.Title), offerSearchText(item.Unit)
		category := ""
		if item.Category != nil {
			category = offerSearchText(strings.Join(append([]string{item.Category.NameAr, item.Category.NameEn}, item.Category.Aliases...), " "))
		}
		score := 0
		if normalized == strconv.FormatInt(item.Id, 10) {
			score = 4
		} else {
			for _, term := range terms {
				if !strings.Contains(title, term) && !strings.Contains(unit, term) && !strings.Contains(category, term) {
					score = -1
					break
				}
			}
			if score < 0 {
				continue
			}
			switch {
			case title == normalized:
				score = 3
			case strings.HasPrefix(title, normalized):
				score = 2
			case strings.Contains(title, normalized):
				score = 1
			}
		}
		matches = append(matches, match{item, score})
	}
	sort.Slice(matches, func(i, j int) bool {
		if matches[i].score != matches[j].score {
			return matches[i].score > matches[j].score
		}
		return matches[i].item.Id < matches[j].item.Id
	})
	result := make([]httpapi.PublicCatalogItem, 0, len(matches))
	for _, m := range matches {
		result = append(result, m.item)
	}
	return result
}
