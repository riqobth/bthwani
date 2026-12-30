package notifications

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"math/rand/v2"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"golang.org/x/oauth2"
	"golang.org/x/oauth2/google"

	"github.com/riqobth/bthwani/backend/internal/modules/notifications/internal/queries"
)

var projectPattern = regexp.MustCompile(`^[a-z][a-z0-9-]{4,28}[a-z0-9]$`)

// FCM is only initialized when the deployment explicitly configures a project.
type FCM struct {
	endpoint string
	client   *http.Client
}

func NewFCM(ctx context.Context, project string) (*FCM, error) {
	if !projectPattern.MatchString(project) {
		return nil, errors.New("invalid FCM project")
	}
	base := &http.Client{Timeout: 10 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	authCtx := context.WithValue(ctx, oauth2.HTTPClient, base)
	source, err := google.DefaultTokenSource(authCtx, "https://www.googleapis.com/auth/firebase.messaging")
	if err != nil {
		return nil, errors.New("FCM credentials unavailable")
	}
	client := &http.Client{Transport: &oauth2.Transport{Source: source, Base: http.DefaultTransport}, Timeout: 12 * time.Second,
		CheckRedirect: base.CheckRedirect}
	return &FCM{endpoint: "https://fcm.googleapis.com/v1/projects/" + project + "/messages:send", client: client}, nil
}

type androidDelivery struct {
	outcome    string
	retryAfter time.Duration
	quota      bool
}

func parseRetryAfter(value string, now time.Time) time.Duration {
	if seconds, err := strconv.ParseInt(value, 10, 64); err == nil && seconds > 0 {
		if seconds > 3600 {
			return 2 * time.Hour
		}
		return time.Duration(seconds) * time.Second
	}
	if date, err := http.ParseTime(value); err == nil && date.After(now) {
		return date.Sub(now)
	}
	return 0
}

// Keep retries bounded and spread requests that failed together.
func androidRetryDelay(attempt int32, requested time.Duration, quota bool) time.Duration {
	if attempt < 1 {
		attempt = 1
	}
	if attempt > 5 {
		attempt = 5
	}
	base := (15 * time.Second) << (attempt - 1)
	if quota && base < time.Minute {
		base = time.Minute
	}
	if requested > base {
		base = requested
	}
	if base > time.Hour {
		return 2 * time.Hour
	}
	delay := base + time.Duration(rand.Int64N(int64(base/2)+1))
	if delay > time.Hour {
		return time.Hour
	}
	return delay
}

func (f *FCM) send(ctx context.Context, token string, jobID int64) androidDelivery {
	// No order, person, address or message content is disclosed to the provider.
	// Android replaces a still-visible notification when a retry uses the same tag.
	tag := "bthwani-order-" + strconv.FormatInt(jobID, 10)
	body, _ := json.Marshal(map[string]any{"message": map[string]any{
		"token": token, "notification": map[string]string{"title": "بثواني", "body": "لديك تحديث جديد. راجع التطبيق."},
		"android": map[string]any{"notification": map[string]string{"channel_id": "bthwani-foreground", "tag": tag}},
	}})
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, f.endpoint, bytes.NewReader(body))
	if err != nil {
		return androidDelivery{outcome: "retry"}
	}
	req.Header.Set("Content-Type", "application/json")
	res, err := f.client.Do(req)
	if err != nil {
		return androidDelivery{outcome: "retry"}
	}
	defer res.Body.Close()
	raw, err := io.ReadAll(io.LimitReader(res.Body, 16385))
	if err != nil || len(raw) > 16384 {
		return androidDelivery{outcome: "retry"}
	}
	if res.StatusCode >= 200 && res.StatusCode < 300 {
		var accepted struct {
			Name string `json:"name"`
		}
		if json.Unmarshal(raw, &accepted) == nil {
			parts := strings.Split(accepted.Name, "/")
			if len(parts) == 4 && parts[0] == "projects" && parts[1] != "" && parts[2] == "messages" && parts[3] != "" {
				return androidDelivery{outcome: "accepted"}
			}
		}
		return androidDelivery{outcome: "retry"}
	}
	if res.StatusCode == 404 {
		var response struct {
			Error struct {
				Details []struct {
					ErrorCode string `json:"errorCode"`
				} `json:"details"`
			} `json:"error"`
		}
		if json.Unmarshal(raw, &response) == nil {
			for _, d := range response.Error.Details {
				if d.ErrorCode == "UNREGISTERED" {
					return androidDelivery{outcome: "invalid"}
				}
			}
		}
	}
	if res.StatusCode == http.StatusTooManyRequests || res.StatusCode >= 500 {
		return androidDelivery{outcome: "retry", retryAfter: parseRetryAfter(res.Header.Get("Retry-After"), time.Now()), quota: res.StatusCode == http.StatusTooManyRequests}
	}
	if res.StatusCode >= 300 && res.StatusCode < 500 {
		return androidDelivery{outcome: "rejected"}
	}
	return androidDelivery{outcome: "retry"}
}

// Run claims durable jobs with leases. Unknown network outcomes may be retried.
// Tokens and provider response bodies are never logged.
func (a *Notifications) Run(ctx context.Context, f *FCM) {
	ticker := time.NewTicker(10 * time.Second)
	defer ticker.Stop()
	for {
		a.deliverBatch(ctx, f)
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}
func (a *Notifications) deliverBatch(ctx context.Context, f *FCM) {
	if ctx.Err() != nil {
		return
	}
	id := uuid.New()
	lease := pgtype.UUID{Bytes: id, Valid: true}
	claimCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
	jobs, err := a.queries.ClaimAndroid(claimCtx, lease)
	cancel()
	if err != nil {
		slog.Warn("push queue claim failed")
		return
	}
	var accepted, invalid, rejected, retry, finishFailed atomic.Int64
	var wg sync.WaitGroup
	slots := make(chan struct{}, 4)
	for _, job := range jobs {
		if ctx.Err() != nil {
			break
		}
		slots <- struct{}{}
		wg.Add(1)
		go func(job queries.ClaimAndroidRow) {
			defer wg.Done()
			defer func() { <-slots }()
			sendCtx, stop := context.WithTimeout(ctx, 12*time.Second)
			outcome := a.dispatchAndroid(sendCtx, f, job, lease)
			stop()
			finishCtx, finishStop := context.WithTimeout(context.WithoutCancel(ctx), 5*time.Second)
			defer finishStop()
			delay := time.Duration(0)
			if outcome.outcome == "retry" {
				delay = androidRetryDelay(job.Attempts, outcome.retryAfter, outcome.quota)
				if delay > time.Hour {
					outcome.outcome = "rejected"
					delay = 0
				}
			}
			switch outcome.outcome {
			case "accepted":
				accepted.Add(1)
			case "invalid":
				invalid.Add(1)
			case "rejected":
				rejected.Add(1)
			default:
				retry.Add(1)
			}
			finishOutcome := outcome.outcome
			if finishOutcome == "accepted" {
				finishOutcome = "sent"
			}
			if err := a.queries.FinishAndroid(finishCtx, queries.FinishAndroidParams{
				Job: job.JobID, Lease: lease, Token: job.Token, Outcome: finishOutcome, DelaySeconds: int32((delay + time.Second - 1) / time.Second)}); err != nil {
				finishFailed.Add(1)
			}
		}(job)
	}
	wg.Wait()
	if retry.Load() > 0 || rejected.Load() > 0 || finishFailed.Load() > 0 {
		slog.Warn("push delivery incomplete", "accepted", accepted.Load(), "invalid", invalid.Load(), "rejected", rejected.Load(),
			"retry", retry.Load(), "finish_failed", finishFailed.Load())
	}
}

// Recheck the lease, token and current recipient before disclosing the token
// to the provider. The provider may still accept a request after revocation.
func (a *Notifications) dispatchAndroid(ctx context.Context, f *FCM, job queries.ClaimAndroidRow, lease pgtype.UUID) androidDelivery {
	authorized, err := a.queries.AuthorizeAndroid(ctx, queries.AuthorizeAndroidParams{
		Job: job.JobID, Lease: lease, Token: job.Token,
	})
	if err != nil || !authorized {
		return androidDelivery{outcome: "retry"}
	}
	return f.send(ctx, job.Token, job.JobID)
}
