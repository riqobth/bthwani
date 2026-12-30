package mobility

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/mobility/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func writeDestinationChange(w http.ResponseWriter, raw []byte, err error, ride int64, id *uuid.UUID) {
	writeOfferResult(w, raw, err, func(c httpapi.RideDestinationChange) bool {
		if c.Id == uuid.Nil || (id != nil && c.Id != *id) || c.RideId != ride || !httpapi.ValidSafeID(c.BaseRevision) ||
			!httpapi.ValidSafeID(c.Original.AreaId) || !httpapi.ValidSafeID(c.Original.FareMinor) ||
			!httpapi.ValidCurrencyCodeSyntax(c.Original.Currency) || !httpapi.ValidSafeID(c.Destination.AreaId) ||
			!validCoord(c.Destination.Latitude, -90, 90) || !validCoord(c.Destination.Longitude, -180, 180) || c.ExpiresAt.IsZero() ||
			!httpapi.ValidSafeID(c.CeilingMinor) || !c.Basis.IsEstimate || c.Basis.Currency != c.Original.Currency ||
			!httpapi.ValidSafeID(c.Basis.MinimumFareMinor) || c.Basis.BasisSummary == "" {
			return false
		}
		switch c.State {
		case "requested", "declined", "expired", "support":
		case "proposed", "accepted":
			if c.ProposalMinor == nil {
				return false
			}
		default:
			return false
		}
		if c.ProposalMinor != nil && (*c.ProposalMinor < 1 || *c.ProposalMinor > c.CeilingMinor) {
			return false
		}
		return (c.State == "accepted") == (c.AppliedRevision != nil) && (c.State == "support") == (c.SupportCaseId != nil)
	})
}

func (a Mobility) readDestination(w http.ResponseWriter, r *http.Request, id int64, change *uuid.UUID) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 || (change != nil && *change == uuid.Nil) {
		httpapi.WriteError(w, 400)
		return
	}
	var key pgtype.UUID
	if change != nil {
		key = pgtype.UUID{Bytes: *change, Valid: true}
	}
	raw, err := a.queries.ReadRideDestinationChange(r.Context(), queries.ReadRideDestinationChangeParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id, ChangeID: key,
	})
	writeDestinationChange(w, raw, err, id, change)
}

func (a Mobility) ReadRideDestinationChange(w http.ResponseWriter, r *http.Request, id int64) {
	a.readDestination(w, r, id, nil)
}

func (a Mobility) ReadExactRideDestinationChange(w http.ResponseWriter, r *http.Request, id int64, change uuid.UUID) {
	a.readDestination(w, r, id, &change)
}

func (a Mobility) ReadOperatorRideDestinationChange(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadOperatorRideDestinationChange(r.Context(), queries.ReadOperatorRideDestinationChangeParams{Target: id})
	writeDestinationChange(w, raw, err, id, nil)
}

func (a Mobility) ChangeRideDestination(w http.ResponseWriter, r *http.Request, id int64) {
	w.Header().Set("Cache-Control", "no-store")
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	var body struct {
		httpapi.RideDestinationCommand
		Destination *struct {
			httpapi.RideDestinationPoint
			Latitude  *float64 `json:"latitude"`
			Longitude *float64 `json:"longitude"`
		} `json:"destination,omitempty"`
	}
	if !httpapi.ValidSafeID(id) || len(r.URL.Query()) != 0 || !httpapi.DecodeJSONBody(r, 4096, &body) ||
		body.Id == uuid.Nil || !httpapi.ValidSafeID(body.Revision) {
		httpapi.WriteError(w, 400)
		return
	}
	args := queries.ChangeRideDestinationParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, Target: id,
		ChangeID: pgtype.UUID{Bytes: body.Id, Valid: true}, Action: string(body.Action), Expected: body.Revision,
	}
	switch body.Action {
	case "request":
		if body.Destination == nil || body.AmountMinor != nil || !httpapi.ValidSafeID(body.Destination.AreaId) ||
			!httpapi.ValidTextField(body.Destination.Address, 240) {
			httpapi.WriteError(w, 400)
			return
		}
		d := body.Destination
		note, valid := optionalRideAccessNote(d.AccessNote)
		lat, lng, coords := optionalRideCoordPair(d.Latitude, d.Longitude)
		if !valid || !coords || !lat.Valid {
			httpapi.WriteError(w, 400)
			return
		}
		args.Area = pgtype.Int8{Int64: d.AreaId, Valid: true}
		args.Address = pgtype.Text{String: d.Address, Valid: true}
		args.Note, args.Lat, args.Lng = note, lat, lng
	case "propose", "accept", "decline", "support":
		if body.Destination != nil || (body.Action == "propose" && (body.AmountMinor == nil || !httpapi.ValidSafeID(*body.AmountMinor))) ||
			(body.Action != "propose" && body.AmountMinor != nil) {
			httpapi.WriteError(w, 400)
			return
		}
		args.CommandKey = args.ChangeID
		if body.AmountMinor != nil {
			args.Amount = pgtype.Int8{Int64: *body.AmountMinor, Valid: true}
		}
	default:
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ChangeRideDestination(r.Context(), args)
	writeDestinationChange(w, raw, err, id, &body.Id)
}
