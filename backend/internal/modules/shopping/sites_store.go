package shopping

import (
	"context"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/shopping/internal/queries"
)

func (s *Store) ListPublicSites(ctx context.Context) ([]byte, error) {
	return s.queries.ListSites(ctx, queries.ListSitesParams{})
}

func (s *Store) ListOperatorSites(ctx context.Context, subject uuid.UUID) ([]byte, error) {
	return s.queries.ListSites(ctx, queries.ListSitesParams{
		Subject: pgUUID(subject), IncludeInactive: true,
	})
}

func (s *Store) CreateSite(ctx context.Context, subject, key uuid.UUID, name, domain string, active bool) ([]byte, error) {
	return s.queries.SaveSite(ctx, queries.SaveSiteParams{
		Subject: pgUUID(subject), TargetKey: pgUUID(key),
		Name: name, Domain: domain, Enabled: active,
	})
}

func (s *Store) UpdateSite(ctx context.Context, subject uuid.UUID, id, revision int64, name, domain string, active bool) ([]byte, error) {
	return s.queries.SaveSite(ctx, queries.SaveSiteParams{
		Subject: pgUUID(subject), Target: id,
		ExpectedRevision: pgtype.Int8{Int64: revision, Valid: true},
		Name:             name, Domain: domain, Enabled: active,
	})
}
