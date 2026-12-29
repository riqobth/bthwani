package commerce

import (
	"context"
	"encoding/json"
)

// ReadIntegrationStoreOrders returns the minimal projection for an already
// authorized Store integration.
func (a *Commerce) ReadIntegrationStoreOrders(ctx context.Context, store int64) (json.RawMessage, error) {
	raw, err := a.queries.ReadIntegrationStoreOrders(ctx, store)
	return json.RawMessage(raw), err
}
