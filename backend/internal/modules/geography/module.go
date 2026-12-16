package geography

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/geography/internal/queries"
)

type Geography struct {
	queries         *queries.Queries
	requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New(db *pgxpool.Pool, requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Geography {
	return &Geography{queries: queries.New(db), requireOperator: requireOperator}
}
