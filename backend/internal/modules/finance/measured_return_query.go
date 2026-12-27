package finance

import (
	"context"
	"encoding/json"

	"github.com/jackc/pgx/v5/pgtype"
)

// readReturnMeasuredEvidence projects physical terms only for rows returned by
// the authorized evidence owner. The snapshot owner verifies the receipt first.
// Kept outside internal/queries/ so sqlc-generated packages contain no hand-written Go files.
// TODO(#23, #52): replace the cross-domain LEFT JOIN on commerce.operator_order_items
// with a dedicated owner read contract or SQL view.
func (a Finance) readReturnMeasuredEvidence(ctx context.Context, subject pgtype.UUID, beforeOrder, beforeItem pgtype.Int8,
	attestation, coupon bool) ([]byte, error) {
	var result []byte
	err := a.db.QueryRow(ctx, `
WITH authorized AS MATERIALIZED (
 SELECT CASE WHEN $5::boolean THEN finance.read_return_payment_evidence_with_coupons($1::uuid,$2::bigint,$3::bigint,$4::boolean)
 ELSE finance.read_return_payment_evidence_page($1::uuid,$2::bigint,$3::bigint,$4::boolean) END AS page
)
SELECT CASE WHEN jsonb_typeof(a.page)='object' AND jsonb_typeof(a.page->'items')='array'
 THEN jsonb_set(a.page,'{items}',coalesce((
  SELECT jsonb_agg(e.value || CASE WHEN m.measured_quantity IS NULL THEN '{}'::jsonb
   ELSE jsonb_build_object('measuredQuantity',m.measured_quantity) END ORDER BY e.ordinality)
  FROM jsonb_array_elements(a.page->'items') WITH ORDINALITY e(value,ordinality)
  LEFT JOIN commerce.operator_order_items m
   ON m.order_id=(e.value->>'orderId')::bigint AND m.item_id=(e.value->>'itemId')::bigint
 ),'[]'::jsonb)) ELSE a.page END FROM authorized a`, subject, beforeOrder, beforeItem, attestation, coupon).Scan(&result)
	return result, err
}

// attestReturnMeasuredEvidence records the complete reviewed physical and price snapshot.
func (a Finance) attestReturnMeasuredEvidence(ctx context.Context, subject pgtype.UUID, order, item int64,
	version string, measurement json.RawMessage) ([]byte, error) {
	var result []byte
	err := a.db.QueryRow(ctx, `SELECT finance.attest_return_measured_evidence($1::uuid,$2::bigint,$3::bigint,$4::text,$5::jsonb)`,
		subject, order, item, version, measurement).Scan(&result)
	return result, err
}
