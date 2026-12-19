package fulfillment

import (
	"context"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
)

// Fulfillment owns the fulfillment HTTP operations and private query bindings.
// The composition root supplies authenticated subject and Store ownership capabilities.
type Fulfillment struct {
	queries         *queries.Queries
	subject         func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	linkedSubject   func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	ownsStore       func(context.Context, uuid.UUID, int64) (bool, error)
}

func New(db *pgxpool.Pool,
	subject, linkedSubject, requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool),
	ownsStore func(context.Context, uuid.UUID, int64) (bool, error),
) *Fulfillment {
	return &Fulfillment{queries: queries.New(db), subject: subject, linkedSubject: linkedSubject, requireOperator: requireOperator, ownsStore: ownsStore}
}
