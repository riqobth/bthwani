package shopping

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/modules/shopping/internal/queries"
)

// HubRequest contains only the information needed to identify and receive a parcel.
type HubRequest struct {
	ID               int64       `json:"id"`
	ProductURL       string      `json:"productUrl"`
	OptionsText      string      `json:"optionsText"`
	Quantity         int64       `json:"quantity"`
	State            State       `json:"state"`
	Revision         int64       `json:"revision"`
	PurchaseRef      *string     `json:"purchaseRef"`
	PurchaseVerified bool        `json:"purchaseVerified"`
	Receipt          *HubReceipt `json:"receipt,omitempty"`
}

type HubReceipt struct {
	ConditionNote string    `json:"conditionNote"`
	ReceivedAt    time.Time `json:"receivedAt"`
	FromRevision  *int64    `json:"fromRevision"`
}

func (s *Store) RecordHubReceipt(ctx context.Context, subject uuid.UUID, requestID, expectedRevision int64, note string) (int64, error) {
	return s.queries.RecordHubReceipt(ctx, queries.RecordHubReceiptParams{
		Subject:          pgUUID(subject),
		TargetRequestID:  requestID,
		ExpectedRevision: expectedRevision,
		Note:             note,
	})
}

func (s *Store) ListHubRequests(ctx context.Context, subject uuid.UUID, before *int64) ([]HubRequest, error) {
	rows, err := s.queries.ListHubRequests(ctx, queries.ListHubRequestsParams{
		Subject:  pgUUID(subject),
		BeforeID: pgOptionalInt8(before),
	})
	if err != nil {
		return nil, err
	}
	out := make([]HubRequest, 0, len(rows))
	for _, row := range rows {
		r := HubRequest{
			ID:               row.ID,
			ProductURL:       row.ProductUrl,
			OptionsText:      row.OptionsText,
			Quantity:         row.Quantity,
			State:            State(row.State),
			Revision:         row.Revision,
			PurchaseRef:      pgTextPtr(row.PurchaseRef),
			PurchaseVerified: row.PurchaseVerified,
		}
		if row.ReceivedAt.Valid && row.ConditionNote.Valid {
			r.Receipt = &HubReceipt{
				ConditionNote: row.ConditionNote.String,
				ReceivedAt:    row.ReceivedAt.Time,
				FromRevision:  pgInt8Ptr(row.FromRevision),
			}
		}
		out = append(out, r)
	}
	return out, nil
}
