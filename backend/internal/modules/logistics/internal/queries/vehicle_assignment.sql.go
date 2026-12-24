package queries

import (
	"context"

	"github.com/jackc/pgx/v5/pgtype"
)

const captainTransitionParcelWithVehicle = `-- name: CaptainTransitionParcelWithVehicle :one
SELECT logistics.captain_transition_parcel_with_vehicle(
    $1::uuid, $2::bigint, $3::bigint, $4::text, $5::bigint, $6::bigint, $7::bigint
)::jsonb AS parcel
`

type CaptainTransitionParcelWithVehicleParams struct {
	Subject           pgtype.UUID
	TargetID          int64
	ExpectedRevision  int64
	Action            string
	VehicleID         pgtype.Int8
	SelectionRevision pgtype.Int8
	IdentityRevision  pgtype.Int8
}

func (q *Queries) CaptainTransitionParcelWithVehicle(ctx context.Context, arg CaptainTransitionParcelWithVehicleParams) ([]byte, error) {
	row := q.db.QueryRow(ctx, captainTransitionParcelWithVehicle,
		arg.Subject, arg.TargetID, arg.ExpectedRevision, arg.Action,
		arg.VehicleID, arg.SelectionRevision, arg.IdentityRevision,
	)
	var parcel []byte
	err := row.Scan(&parcel)
	return parcel, err
}
