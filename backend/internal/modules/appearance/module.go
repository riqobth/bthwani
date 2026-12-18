package appearance

import (
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/appearance/internal/queries"
	"net/http"
)

type Appearance struct {
	queries                         *queries.Queries
	requireSubject, requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New(db *pgxpool.Pool, subject, operator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Appearance {
	return &Appearance{queries: queries.New(db), requireSubject: subject, requireOperator: operator}
}
