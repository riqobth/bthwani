package commerce

import (
	"context"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
)

type Commerce struct {
	queries              *queries.Queries
	requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	requireOperator      func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	ownsStore            func(context.Context, uuid.UUID, int64) (bool, error)
	db                   *pgxpool.Pool
}

func New(db *pgxpool.Pool, requireLinkedSubject func(http.ResponseWriter, *http.Request) (uuid.UUID, bool), requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool), ownsStore func(context.Context, uuid.UUID, int64) (bool, error)) *Commerce {
	return &Commerce{queries: queries.New(db), requireLinkedSubject: requireLinkedSubject, requireOperator: requireOperator, ownsStore: ownsStore, db: db}
}
