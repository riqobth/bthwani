package catalog

import (
	"context"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/catalog/internal/queries"
)

type Catalog struct {
	queries              *queries.Queries
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	ownsStore            func(context.Context, uuid.UUID, int64) (bool, error)
	isPublishedStore     func(context.Context, int64) (bool, error)
}

func New(db *pgxpool.Pool, requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool), ownsStore func(context.Context, uuid.UUID, int64) (bool, error), isPublishedStore func(context.Context, int64) (bool, error)) *Catalog {
	return &Catalog{queries: queries.New(db), requireLinkedSubject: requireLinkedSubject, ownsStore: ownsStore, isPublishedStore: isPublishedStore}
}
