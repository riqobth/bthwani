package shopping

import (
	"context"
	"encoding/json"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/modules/shopping/internal/queries"
)

// PurchaseRecord is visible only to authorized sourcing operators.
type PurchaseRecord struct {
	CommandID      uuid.UUID `json:"commandId"`
	Status         string    `json:"status"`
	ExternalRef    *string   `json:"externalRef"`
	DiagnosticCode *string   `json:"diagnosticCode"`
}

type purchaseRowJSON struct {
	CommandID      uuid.UUID `json:"command_id"`
	Status         string    `json:"status"`
	ExternalRef    *string   `json:"external_ref"`
	DiagnosticCode *string   `json:"diagnostic_code"`
}

func (s *Store) OperatorPurchase(ctx context.Context, subject uuid.UUID, id int64) (PurchaseRecord, error) {
	raw, err := s.queries.OperatorPurchase(ctx, queries.OperatorPurchaseParams{
		Subject:         pgUUID(subject),
		TargetRequestID: id,
	})
	if err != nil {
		return PurchaseRecord{}, err
	}
	var row purchaseRowJSON
	if err := json.Unmarshal(raw, &row); err != nil {
		return PurchaseRecord{}, err
	}
	return PurchaseRecord{
		CommandID:      row.CommandID,
		Status:         row.Status,
		ExternalRef:    row.ExternalRef,
		DiagnosticCode: row.DiagnosticCode,
	}, nil
}

func (s *Store) BeginPurchase(ctx context.Context, subject uuid.UUID, id, revision int64, command uuid.UUID) (int64, error) {
	return s.queries.BeginPurchase(ctx, queries.BeginPurchaseParams{
		Subject:          pgUUID(subject),
		TargetRequestID:  id,
		ExpectedRevision: revision,
		TargetCommandID:  pgUUID(command),
	})
}

func (s *Store) RecordPurchaseOutcome(ctx context.Context, subject uuid.UUID, id, revision int64, command uuid.UUID, outcome PurchaseOutcome, ref, diagnostic *string) (int64, error) {
	return s.queries.RecordPurchaseOutcome(ctx, queries.RecordPurchaseOutcomeParams{
		Subject:          pgUUID(subject),
		TargetRequestID:  id,
		ExpectedRevision: revision,
		TargetCommandID:  pgUUID(command),
		Outcome:          string(outcome),
		ExtRef:           pgOptionalText(ref),
		Diag:             pgOptionalText(diagnostic),
	})
}
