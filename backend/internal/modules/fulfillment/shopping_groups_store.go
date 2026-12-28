package fulfillment

import (
	"context"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/modules/fulfillment/internal/queries"
)

func (s *Fulfillment) ListGroupCandidates(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error) {
	return s.queries.ListGroupCandidates(ctx, queries.ListGroupCandidatesParams{
		Subject:  groupUUID(subject),
		BeforeID: groupOptionalInt8(beforeID),
	})
}

func (s *Fulfillment) ListGroupReadyRequests(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error) {
	return s.queries.ListGroupReadyRequests(ctx, queries.ListGroupReadyRequestsParams{
		Subject:  groupUUID(subject),
		BeforeID: groupOptionalInt8(beforeID),
	})
}

func (s *Fulfillment) ListGroups(ctx context.Context, subject uuid.UUID, audience string, beforeID *int64) ([]byte, error) {
	return s.queries.ListGroups(ctx, queries.ListGroupsParams{
		Subject:  groupUUID(subject),
		Audience: audience,
		BeforeID: groupOptionalInt8(beforeID),
	})
}

func (s *Fulfillment) CreateGroup(ctx context.Context, subject, key uuid.UUID, captain, vehicle, selectionRev, identityRev int64, requests []byte) ([]byte, error) {
	return s.queries.CreateGroup(ctx, queries.CreateGroupParams{
		Subject:      groupUUID(subject),
		TargetKey:    groupUUID(key),
		Captain:      captain,
		Vehicle:      vehicle,
		SelectionRev: selectionRev,
		IdentityRev:  identityRev,
		Requests:     requests,
	})
}

func (s *Fulfillment) RespondGroup(ctx context.Context, subject, key uuid.UUID, id, expectedRev int64, action string) ([]byte, error) {
	return s.queries.RespondGroup(ctx, queries.RespondGroupParams{
		Subject:   groupUUID(subject),
		TargetKey: groupUUID(key),
		Target:    id,
		Expected:  expectedRev,
		Action:    action,
	})
}

func (s *Fulfillment) CancelGroupItem(ctx context.Context, subject, key uuid.UUID, id, requestID, expectedGroup, expectedItem int64) ([]byte, error) {
	return s.queries.CancelGroupItem(ctx, queries.CancelGroupItemParams{
		Subject:       groupUUID(subject),
		TargetKey:     groupUUID(key),
		Target:        id,
		Request:       requestID,
		ExpectedGroup: expectedGroup,
		ExpectedItem:  expectedItem,
	})
}

func (s *Fulfillment) ActGroupItem(ctx context.Context, subject, key uuid.UUID, id, requestID, expectedGroup, expectedItem int64, action string, note *string) ([]byte, error) {
	return s.queries.ActGroupItem(ctx, queries.ActGroupItemParams{
		Subject:       groupUUID(subject),
		TargetKey:     groupUUID(key),
		Target:        id,
		Request:       requestID,
		ExpectedGroup: expectedGroup,
		ExpectedItem:  expectedItem,
		Action:        action,
		Note:          groupOptionalText(note),
	})
}

func (s *Fulfillment) CaptainGroupItemDetails(ctx context.Context, subject uuid.UUID, id, requestID int64) ([]byte, error) {
	return s.queries.CaptainGroupItemDetails(ctx, queries.CaptainGroupItemDetailsParams{
		Subject: groupUUID(subject),
		Target:  id,
		Request: requestID,
	})
}

func (s *Fulfillment) ConfirmGroupDelivery(ctx context.Context, subject, key uuid.UUID, id, requestID, expectedItem int64, proof string) ([]byte, error) {
	return s.queries.ConfirmGroupDelivery(ctx, queries.ConfirmGroupDeliveryParams{
		Subject:      groupUUID(subject),
		TargetKey:    groupUUID(key),
		Target:       id,
		Request:      requestID,
		ExpectedItem: expectedItem,
		Proof:        proof,
	})
}

func (s *Fulfillment) CustomerGroupDeliveries(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error) {
	return s.queries.CustomerGroupDeliveries(ctx, queries.CustomerGroupDeliveriesParams{
		Subject:  groupUUID(subject),
		BeforeID: groupOptionalInt8(beforeID),
	})
}

func (s *Fulfillment) ListGroupHubItems(ctx context.Context, subject uuid.UUID, beforeID *int64) ([]byte, error) {
	return s.queries.ListGroupHubItems(ctx, queries.ListGroupHubItemsParams{
		Subject:  groupUUID(subject),
		BeforeID: groupOptionalInt8(beforeID),
	})
}

func (s *Fulfillment) ListLegacyGroups(ctx context.Context, subject uuid.UUID) ([]byte, error) {
	return s.queries.ListLegacyGroups(ctx, groupUUID(subject))
}

func (s *Fulfillment) ResolveLegacyGroup(ctx context.Context, subject, key uuid.UUID, id, expectedRev int64, note string) ([]byte, error) {
	return s.queries.ResolveLegacyGroup(ctx, queries.ResolveLegacyGroupParams{
		Subject:   groupUUID(subject),
		TargetKey: groupUUID(key),
		Target:    id,
		Expected:  expectedRev,
		Note:      note,
	})
}

func (s *Fulfillment) ConfirmLegacyDelivery(ctx context.Context, subject, key uuid.UUID, id, expectedRev int64) ([]byte, error) {
	return s.queries.ConfirmLegacyDelivery(ctx, queries.ConfirmLegacyDeliveryParams{
		Subject:   groupUUID(subject),
		TargetKey: groupUUID(key),
		Target:    id,
		Expected:  expectedRev,
	})
}
