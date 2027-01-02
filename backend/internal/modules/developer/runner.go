package developer

import (
	"context"
	"time"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/platform/observability"
)

// ClaimedDelivery represents a leased webhook delivery attempt ready for dispatch.
type ClaimedDelivery struct {
	DeliveryID              int64
	EndpointID              int64
	DestinationURL          string
	SigningSecretCiphertext string
	EventID                 string
	EventType               string
	Attempt                 int
	Payload                 []byte
}

// DeliveryQueue abstracts durable webhook event enqueueing, leasing, and result recording.
type DeliveryQueue interface {
	EnqueueWebhookDelivery(ctx context.Context, ownerScope, eventID, eventType string, payload []byte) (int32, error)
	ClaimPendingWebhookDeliveries(ctx context.Context, claimID uuid.UUID, batchLimit, leaseSeconds int32) ([]ClaimedDelivery, error)
	WebhookDispatchAllowed(ctx context.Context, deliveryID int64, claimID uuid.UUID) (bool, error)
	RecordWebhookDeliveryResult(ctx context.Context, deliveryID int64, claimID uuid.UUID, result DeliveryResult) error
}

// DeliverFunc matches DeliverWebhook for dependency injection in tests.
type DeliverFunc func(ctx context.Context, destinationURL, signingSecret, eventID string, attempt int, body []byte, now time.Time, allowLoopbackHTTP bool) (DeliveryResult, error)

// DeliveryRunner claims pending webhook deliveries and dispatches them with
// bounded retries, preserving event_id and persisting redacted diagnostics.
type DeliveryRunner struct {
	queue             DeliveryQueue
	cipher            *SecretCipher
	allowLoopbackHTTP bool
	batchSize         int32
	leaseSeconds      int32
	deliver           DeliverFunc
	now               func() time.Time
}

func NewDeliveryRunner(queue DeliveryQueue, cipher *SecretCipher, allowLoopbackHTTP bool) *DeliveryRunner {
	return &DeliveryRunner{
		queue:             queue,
		cipher:            cipher,
		allowLoopbackHTTP: allowLoopbackHTTP,
		batchSize:         20,
		leaseSeconds:      30,
		deliver:           DeliverWebhook,
		now:               func() time.Time { return time.Now().UTC() },
	}
}

// ProcessOnce leases and dispatches up to batchSize pending webhook deliveries.
func (r *DeliveryRunner) ProcessOnce(ctx context.Context) (int, error) {
	if r == nil || r.queue == nil || r.cipher == nil {
		return 0, ErrWebhookSigningUnconfigured
	}
	processed := 0
	for n := int32(0); n < r.batchSize; n++ {
		claimID := uuid.New()
		claimed, err := r.queue.ClaimPendingWebhookDeliveries(ctx, claimID, 1, r.leaseSeconds)
		if err != nil {
			return processed, err
		}
		if len(claimed) == 0 {
			break
		}
		item := claimed[0]
		allowed, err := r.queue.WebhookDispatchAllowed(ctx, item.DeliveryID, claimID)
		if err != nil {
			return processed, err
		}
		if !allowed {
			continue
		}
		now := r.now()
		secret, decErr := r.cipher.Decrypt(item.SigningSecretCiphertext)
		var res DeliveryResult
		if decErr != nil {
			res = DeliveryResult{
				EventID:        item.EventID,
				Attempt:        item.Attempt,
				Status:         DeliveryFailed,
				DiagnosticCode: "secret_decrypt_failed",
			}
		} else {
			res, _ = r.deliver(ctx, item.DestinationURL, secret, item.EventID, item.Attempt, item.Payload, now, r.allowLoopbackHTTP)
			res.EventID = item.EventID
			res.Attempt = item.Attempt
			if res.DiagnosticCode != "" {
				res.DiagnosticCode = RedactDiagnostic(res.DiagnosticCode)
			}
			// Never schedule retries beyond MaxDeliveryAttempts.
			if res.Attempt >= MaxDeliveryAttempts {
				res.NextRetryAt = nil
			}
		}
		if err := r.queue.RecordWebhookDeliveryResult(ctx, item.DeliveryID, claimID, res); err != nil {
			return processed, err
		}
		processed++
	}
	return processed, nil
}

// Run polls and processes pending webhook deliveries until ctx is cancelled.
func (r *DeliveryRunner) Run(ctx context.Context, interval time.Duration) {
	if r == nil || r.queue == nil || r.cipher == nil {
		return
	}
	if interval <= 0 {
		interval = 2 * time.Second
	}
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		finish := observability.StartJob(ctx)
		processed, err := r.ProcessOnce(ctx)
		if processed > 0 || err != nil {
			finish(err)
		}
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}
