package commerce

import (
	"context"

	"github.com/jackc/pgx/v5/pgtype"
)

// recordMeasuredReturnInspection invokes the physical receipt owner in one transaction.
// Kept outside internal/queries/ so sqlc-generated packages contain no hand-written Go files.
func (a Commerce) recordMeasuredReturnInspection(ctx context.Context, subject pgtype.UUID, store, order, item int64,
	kind string, receivedBase int32, action string, condition pgtype.Text) ([]byte, error) {
	var result []byte
	err := a.db.QueryRow(ctx, `
SELECT commerce.record_measured_return_inspection($1::uuid,$2::bigint,$3::bigint,$4::bigint,
 $5::text,$6::integer,$7::text,$8::text)`, subject, store, order, item, kind, receivedBase, action, condition).Scan(&result)
	return result, err
}
