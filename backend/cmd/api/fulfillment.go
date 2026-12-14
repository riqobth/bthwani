package main

import (
	"context"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment"
	merchantsqueries "github.com/riqobth/bthwani/backend/internal/modules/merchants/queries"
)

func (a api) fulfillmentHandler() *fulfillment.Handler {
	return fulfillment.New(a.db, a.subject, a.requireStoreOwner, a.ownsStore)
}

func (a api) ownsStore(ctx context.Context, subject uuid.UUID, storeID int64) (bool, error) {
	return a.merchantsQueries.IsStoreOwner(ctx, merchantsqueries.IsStoreOwnerParams{
		ProviderSubject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: storeID,
	})
}
