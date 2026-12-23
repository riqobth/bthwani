package mobility

import (
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/mobility/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Mobility) RateCustomerRide(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeObjectFields(r.Body, 1024, "rating")
	rating, valid := httpapi.ParseStrictInt64(fields["rating"], 1, 5)
	if !ok || !valid {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.RateCustomerRide(r.Context(), queries.RateCustomerRideParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, TargetID: id, Score: rating,
	})
	writeRideResult(w, raw, err, id)
}
