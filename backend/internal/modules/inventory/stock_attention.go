package inventory

// StockAttention describes a physical balance requiring review.
type StockAttention string

const (
	AttentionEmpty StockAttention = "empty"
	AttentionLow   StockAttention = "low"
)

// ClassifyStock is the shared threshold for physical stock review.
func ClassifyStock(availableQuantity int32) (StockAttention, bool) {
	switch {
	case availableQuantity == 0:
		return AttentionEmpty, true
	case availableQuantity > 0 && availableQuantity <= 3:
		return AttentionLow, true
	default:
		return "", false
	}
}
