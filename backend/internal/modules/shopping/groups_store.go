package shopping

import (
	"context"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/modules/shopping/internal/queries"
)

func (s *Store) ListGroupCandidates(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error) {
	return s.queries.ListGroupCandidates(ctx, queries.ListGroupCandidatesParams{
		Subject:  pgUUID(subject),
		BeforeID: pgOptionalInt8(beforeID),
	})
}

func (s *Store) ListGroupReadyRequests(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error) {
	return s.queries.ListGroupReadyRequests(ctx, queries.ListGroupReadyRequestsParams{
		Subject:  pgUUID(subject),
		BeforeID: pgOptionalInt8(beforeID),
	})
}

func (s *Store) ListGroups(ctx context.Context, subject uuid.UUID, audience string, beforeID *int64) ([]byte, error) {
	return s.queries.ListGroups(ctx, queries.ListGroupsParams{
		Subject:  pgUUID(subject),
		Audience: audience,
		BeforeID: pgOptionalInt8(beforeID),
	})
}

func (s *Store) CreateGroup(ctx context.Context, subject, key uuid.UUID, captain, vehicle, selectionRev, identityRev int64, requests []byte) ([]byte, error) {
	return s.queries.CreateGroup(ctx, queries.CreateGroupParams{
		Subject:      pgUUID(subject),
		TargetKey:    pgUUID(key),
		Captain:      captain,
		Vehicle:      vehicle,
		SelectionRev: selectionRev,
		IdentityRev:  identityRev,
		Requests:     requests,
	})
}

func (s *Store) RespondGroup(ctx context.Context, subject, key uuid.UUID, id, expectedRev int64, action string) ([]byte, error) {
	return s.queries.RespondGroup(ctx, queries.RespondGroupParams{
		Subject:   pgUUID(subject),
		TargetKey: pgUUID(key),
		Target:    id,
		Expected:  expectedRev,
		Action:    action,
	})
}

func (s *Store) CancelGroupItem(ctx context.Context, subject, key uuid.UUID, id, requestID, expectedGroup, expectedItem int64) ([]byte, error) {
	return s.queries.CancelGroupItem(ctx, queries.CancelGroupItemParams{
		Subject:       pgUUID(subject),
		TargetKey:     pgUUID(key),
		Target:        id,
		Request:       requestID,
		ExpectedGroup: expectedGroup,
		ExpectedItem:  expectedItem,
	})
}

func (s *Store) ActGroupItem(ctx context.Context, subject, key uuid.UUID, id, requestID, expectedGroup, expectedItem int64, action string, note *string) ([]byte, error) {
	return s.queries.ActGroupItem(ctx, queries.ActGroupItemParams{
		Subject:       pgUUID(subject),
		TargetKey:     pgUUID(key),
		Target:        id,
		Request:       requestID,
		ExpectedGroup: expectedGroup,
		ExpectedItem:  expectedItem,
		Action:        action,
		Note:          pgOptionalText(note),
	})
}

func (s *Store) CaptainGroupItemDetails(ctx context.Context, subject uuid.UUID, id, requestID int64) ([]byte, error) {
	return s.queries.CaptainGroupItemDetails(ctx, queries.CaptainGroupItemDetailsParams{
		Subject: pgUUID(subject),
		Target:  id,
		Request: requestID,
	})
}

func (s *Store) ConfirmGroupDelivery(ctx context.Context, subject, key uuid.UUID, id, requestID, expectedItem int64, proof string) ([]byte, error) {
	return s.queries.ConfirmGroupDelivery(ctx, queries.ConfirmGroupDeliveryParams{
		Subject:      pgUUID(subject),
		TargetKey:    pgUUID(key),
		Target:       id,
		Request:      requestID,
		ExpectedItem: expectedItem,
		Proof:        proof,
	})
}

func (s *Store) CustomerGroupDeliveries(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error) {
	return s.queries.CustomerGroupDeliveries(ctx, queries.CustomerGroupDeliveriesParams{
		Subject:  pgUUID(subject),
		BeforeID: pgOptionalInt8(beforeID),
	})
}

func (s *Store) ListGroupHubItems(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error) {
	return s.queries.ListGroupHubItems(ctx, queries.ListGroupHubItemsParams{
		Subject:  pgUUID(subject),
		BeforeID: pgOptionalInt8(beforeID),
	})
}

func (s *Store) ListLegacyGroups(ctx context.Context, subject uuid.UUID) ([]byte, error) {
	return s.queries.ListLegacyGroups(ctx, pgUUID(subject))
}

func (s *Store) ResolveLegacyGroup(ctx context.Context, subject, key uuid.UUID, id, expectedRev int64, note string) ([]byte, error) {
	return s.queries.ResolveLegacyGroup(ctx, queries.ResolveLegacyGroupParams{
		Subject:   pgUUID(subject),
		TargetKey: pgUUID(key),
		Target:    id,
		Expected:  expectedRev,
		Note:      note,
	})
}

func (s *Store) ConfirmLegacyDelivery(ctx context.Context, subject, key uuid.UUID, id, expectedRev int64) ([]byte, error) {
	return s.queries.ConfirmLegacyDelivery(ctx, queries.ConfirmLegacyDeliveryParams{
		Subject:   pgUUID(subject),
		TargetKey: pgUUID(key),
		Target:    id,
		Expected:  expectedRev,
	})
}
