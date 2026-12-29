package discovery

import (
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/discovery/internal/queries"
)

type Discovery struct {
	db *pgxpool.Pool
 queries  *queries.Queries
	subject  func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	operator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
}

func New(db *pgxpool.Pool, subject, operator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)) *Discovery {
	return &Discovery{db: db, queries: queries.New(db), subject: subject, operator: operator}
}
