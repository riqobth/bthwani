package merchants

import (
	"context"
	"errors"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/merchants/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type Merchants struct {
	queries                         *queries.Queries
	requireSubject, requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
	requirePersonID                 func(http.ResponseWriter, *http.Request) (int64, bool)
	requireLinkedPersonID           func(http.ResponseWriter, *http.Request, uuid.UUID) (int64, bool)
}

func New(db *pgxpool.Pool,
	requireSubject, requireOperator func(http.ResponseWriter, *http.Request) (uuid.UUID, bool),
	requirePersonID func(http.ResponseWriter, *http.Request) (int64, bool),
	requireLinkedPersonID func(http.ResponseWriter, *http.Request, uuid.UUID) (int64, bool),
) *Merchants {
	return &Merchants{queries: queries.New(db), requireSubject: requireSubject, requireOperator: requireOperator,
		requirePersonID: requirePersonID, requireLinkedPersonID: requireLinkedPersonID}
}

// OwnsStore checks Store ownership at the responsible domain. It does not authenticate a request.
func (a Merchants) OwnsStore(ctx context.Context, subject uuid.UUID, storeID int64) (bool, error) {
	return a.queries.IsStoreOwner(ctx, queries.IsStoreOwnerParams{ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: storeID})
}

// IsPublishedStore reports publication without exposing storage rows or missing-row errors.
func (a Merchants) IsPublishedStore(ctx context.Context, storeID int64) (bool, error) {
	_, err := a.queries.GetPublishedStore(ctx, queries.GetPublishedStoreParams{ID: storeID})
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	return err == nil, err
}

// PublicStorePage contains only the published facts used by the Customer Web page.
type PublicStorePage struct {
	ID             int64
	Name           string
	SearchMetadata httpapi.StoreSearchMetadata
}

func (a Merchants) ReadPublicStorePage(ctx context.Context, storeID int64) (PublicStorePage, bool, error) {
	v, err := a.queries.GetPublishedStore(ctx, queries.GetPublishedStoreParams{ID: storeID})
	if errors.Is(err, pgx.ErrNoRows) {
		return PublicStorePage{}, false, nil
	}
	if err != nil {
		return PublicStorePage{}, false, err
	}
	return PublicStorePage{ID: v.ID, Name: v.Name, SearchMetadata: storeSearchMetadata(v.ID, v.Name, v.AboutAr, v.Indexable)}, true, nil
}
