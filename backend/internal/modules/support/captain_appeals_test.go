package support

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func TestValidCaptainAppeal(t *testing.T) {
	now := time.Now().UTC()
	reviewer := int64(99)
	note := "تم التحقق"

	validSubmitted := httpapi.CaptainAppeal{
		Id:               1,
		CaptainPersonId:  10,
		TargetType:       httpapi.Rating,
		TargetRef:        "delivery:9001",
		OriginalDecision: "تقييم 2 من 5",
		Reason:           "تأخير بسبب إغلاق الطريق",
		State:            httpapi.CaptainAppealStateSubmitted,
		CreatedAt:        now,
		UpdatedAt:        now,
	}
	if !validCaptainAppeal(validSubmitted) {
		t.Fatal("expected submitted captain appeal to be valid")
	}

	resolvedMissingNote := validSubmitted
	resolvedMissingNote.State = httpapi.CaptainAppealStateOverturned
	if validCaptainAppeal(resolvedMissingNote) {
		t.Fatal("expected resolved appeal without outcomeNote/reviewer to be invalid")
	}

	validOverturned := validSubmitted
	validOverturned.State = httpapi.CaptainAppealStateOverturned
	validOverturned.OutcomeNote = &note
	validOverturned.ReviewedBy = &reviewer
	validOverturned.ReviewedAt = &now
	if !validCaptainAppeal(validOverturned) {
		t.Fatal("expected resolved appeal with outcomeNote/reviewer to be valid")
	}
}

func TestCaptainAppealValidationGuards(t *testing.T) {
	allow := func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) {
		return uuid.MustParse("00000000-0000-4000-8000-000000000001"), true
	}
	s := Support{customer: allow, operator: allow}

	// Reject malformed submit request body.
	req := httptest.NewRequest(http.MethodPost, "/captain/appeals", bytes.NewBufferString(`{"targetType":"rating"}`))
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	s.SubmitCaptainAppeal(rec, req)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for incomplete submit payload, got %d", rec.Code)
	}

	// Reject invalid state in operator review.
	req = httptest.NewRequest(http.MethodPost, "/operator/support/captain-appeals/1/review", bytes.NewBufferString(`{"state":"invalid"}`))
	req.Header.Set("Content-Type", "application/json")
	rec = httptest.NewRecorder()
	s.ReviewOperatorCaptainAppeal(rec, req, 1)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for invalid review state, got %d", rec.Code)
	}

	// Reject overturned without outcomeNote.
	req = httptest.NewRequest(http.MethodPost, "/operator/support/captain-appeals/1/review", bytes.NewBufferString(`{"state":"overturned"}`))
	req.Header.Set("Content-Type", "application/json")
	rec = httptest.NewRecorder()
	s.ReviewOperatorCaptainAppeal(rec, req, 1)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for overturned without outcomeNote, got %d", rec.Code)
	}

	// Reject under_review with outcomeNote.
	req = httptest.NewRequest(http.MethodPost, "/operator/support/captain-appeals/1/review", bytes.NewBufferString(`{"state":"under_review","outcomeNote":"note"}`))
	req.Header.Set("Content-Type", "application/json")
	rec = httptest.NewRecorder()
	s.ReviewOperatorCaptainAppeal(rec, req, 1)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for under_review with outcomeNote, got %d", rec.Code)
	}
}
