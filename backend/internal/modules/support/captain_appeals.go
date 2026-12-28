package support

import (
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validCaptainAppeal(a httpapi.CaptainAppeal) bool {
	if !httpapi.ValidSafeID(a.Id) || !httpapi.ValidSafeID(a.CaptainPersonId) ||
		!a.TargetType.Valid() || !httpapi.ValidTextField(a.TargetRef, 120) ||
		!httpapi.ValidTextField(a.OriginalDecision, 1000) || !httpapi.ValidTextField(a.Reason, 1000) ||
		!a.State.Valid() || a.CreatedAt.IsZero() || a.UpdatedAt.IsZero() {
		return false
	}
	resolved := a.State == httpapi.CaptainAppealStateUpheld || a.State == httpapi.CaptainAppealStateOverturned
	if resolved {
		return a.OutcomeNote != nil && httpapi.ValidTextField(*a.OutcomeNote, 1000) &&
			a.ReviewedBy != nil && httpapi.ValidSafeID(*a.ReviewedBy) &&
			a.ReviewedAt != nil && !a.ReviewedAt.IsZero()
	}
	return a.OutcomeNote == nil && a.ReviewedBy == nil && a.ReviewedAt == nil
}

func validCaptainAppealPage(page httpapi.CaptainAppealPage, maxLen int, before *int64) bool {
	if page.Items == nil || len(page.Items) > maxLen || (page.More && len(page.Items) != maxLen) {
		return false
	}
	for i, item := range page.Items {
		if !validCaptainAppeal(item) ||
			(before != nil && item.Id >= *before) ||
			(i > 0 && page.Items[i-1].Id <= item.Id) {
			return false
		}
	}
	return true
}

func (s Support) ListCaptainAppeals(w http.ResponseWriter, r *http.Request, p httpapi.ListCaptainAppealsParams) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	before, ok := cursor(r, p.Before)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ListCaptainAppeals(r.Context(), queries.ListCaptainAppealsParams{
		Subject:  subject,
		BeforeID: before,
	})
	respond(w, raw, err, func(page httpapi.CaptainAppealPage) bool {
		return validCaptainAppealPage(page, 20, p.Before)
	})
}

func (s Support) SubmitCaptainAppeal(w http.ResponseWriter, r *http.Request) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStrictObjectFieldsWithOptional(
		r.Body,
		8192,
		[]string{"requestId", "targetType", "targetRef", "originalDecision", "reason"},
		nil,
	)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	keyText, _ := f["requestId"].(string)
	key, keyOK := requestKey(keyText)
	targetType, _ := f["targetType"].(string)
	targetRef, _ := f["targetRef"].(string)
	originalDecision, _ := f["originalDecision"].(string)
	reason, _ := f["reason"].(string)
	if !keyOK || !httpapi.CaptainAppealTargetType(targetType).Valid() ||
		!httpapi.ValidTextField(targetRef, 120) ||
		!httpapi.ValidTextField(originalDecision, 1000) ||
		!httpapi.ValidTextField(reason, 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.SubmitCaptainAppeal(r.Context(), queries.SubmitCaptainAppealParams{
		Subject:          subject,
		RequestKey:       key,
		TargetType:       targetType,
		TargetRef:        targetRef,
		OriginalDecision: originalDecision,
		Reason:           reason,
	})
	respond(w, raw, err, func(a httpapi.CaptainAppeal) bool {
		return validCaptainAppeal(a) &&
			string(a.TargetType) == targetType &&
			a.TargetRef == targetRef &&
			a.OriginalDecision == originalDecision &&
			a.Reason == reason
	})
}

func (s Support) ListOperatorCaptainAppeals(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorCaptainAppealsParams) {
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	before, ok := cursor(r, p.Before)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	if len(r.URL.Query()["state"]) > 1 {
		httpapi.WriteError(w, 400)
		return
	}
	var stateParam pgtype.Text
	if p.State != nil {
		if !p.State.Valid() {
			httpapi.WriteError(w, 400)
			return
		}
		stateParam = pgtype.Text{String: string(*p.State), Valid: true}
	}
	raw, err := s.queries.OperatorListCaptainAppeals(r.Context(), queries.OperatorListCaptainAppealsParams{
		Subject:     subject,
		BeforeID:    before,
		FilterState: stateParam,
	})
	respond(w, raw, err, func(page httpapi.CaptainAppealPage) bool {
		return validCaptainAppealPage(page, 50, p.Before)
	})
}

func (s Support) ReviewOperatorCaptainAppeal(w http.ResponseWriter, r *http.Request, appealId int64) {
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(appealId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStrictObjectFieldsWithOptional(
		r.Body,
		4096,
		[]string{"state"},
		[]string{"outcomeNote"},
	)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	nextState, _ := f["state"].(string)
	if !httpapi.ReviewCaptainAppealRequestState(nextState).Valid() {
		httpapi.WriteError(w, 400)
		return
	}
	var outcomeNote pgtype.Text
	if rawNote, has := f["outcomeNote"]; has && rawNote != nil {
		note, isStr := rawNote.(string)
		if !isStr || !httpapi.ValidTextField(note, 1000) {
			httpapi.WriteError(w, 400)
			return
		}
		outcomeNote = pgtype.Text{String: note, Valid: true}
	}
	if nextState == string(httpapi.ReviewCaptainAppealRequestStateUnderReview) && outcomeNote.Valid {
		httpapi.WriteError(w, 400)
		return
	}
	if (nextState == string(httpapi.ReviewCaptainAppealRequestStateUpheld) ||
		nextState == string(httpapi.ReviewCaptainAppealRequestStateOverturned)) && !outcomeNote.Valid {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.OperatorReviewCaptainAppeal(r.Context(), queries.OperatorReviewCaptainAppealParams{
		Subject:     subject,
		AppealID:    appealId,
		NextState:   nextState,
		OutcomeNote: outcomeNote,
	})
	respond(w, raw, err, func(a httpapi.CaptainAppeal) bool {
		return validCaptainAppeal(a) && a.Id == appealId && string(a.State) == nextState
	})
}
