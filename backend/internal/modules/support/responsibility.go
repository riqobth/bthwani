package support

import (
	"net/http"
	"regexp"

	"github.com/google/uuid"
	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

var evidenceVersionPattern = regexp.MustCompile("^[a-f0-9]{64}$")

func validResponsibilityEvidence(e httpapi.SupportResponsibilityEvidence, order int64, item *int64) bool {
	c, f, terms := e.Commerce, e.Fulfillment, e.Commission
	if c.Order.Id != order || !httpapi.ValidSafeID(order) || !httpapi.ValidSafeID(c.Order.StoreId) ||
		!httpapi.ValidSafeID(c.Order.Revision) || !c.Order.Status.Valid() ||
		(c.Order.Method != nil && *c.Order.Method != "pickup" && *c.Order.Method != "delivery") ||
		(c.Order.Source != nil && *c.Order.Source != "store" && *c.Order.Source != "bthwani") ||
		c.Returns == nil || len(c.Returns) > 50 || (c.ReturnsTruncated && len(c.Returns) != 50) ||
		f.Events == nil || len(f.Events) > 100 || (f.EventsTruncated && len(f.Events) != 100) ||
		!terms.Source.Valid() || (terms.Source == httpapi.SupportResponsibilityCommissionSourcePreviewAgreement) != (terms.AgreementId != nil) ||
		(terms.AgreementId != nil && *terms.AgreementId == uuid.Nil) {
		return false
	}
	if c.Report != nil && (!c.Report.Reason.Valid() || c.Report.SubmittedAt.IsZero() ||
		(c.Report.AcknowledgedAt != nil && c.Report.AcknowledgedAt.Before(c.Report.SubmittedAt))) {
		return false
	}
	for i, r := range c.Returns {
		if !httpapi.ValidSafeID(r.ItemId) || (item != nil && r.ItemId != *item) ||
			(i > 0 && c.Returns[i-1].ItemId >= r.ItemId) || r.Quantity < 1 || r.Quantity > 10000 ||
			!httpapi.ValidSafeID(r.ReceivedBy) || r.ReceivedAt.IsZero() ||
			(r.Condition == nil) != (r.InspectedAt == nil) || (r.Condition == nil) != (r.InspectedBy == nil) ||
			(r.InspectedBy != nil && !httpapi.ValidSafeID(*r.InspectedBy)) ||
			(r.InspectedAt != nil && r.InspectedAt.Before(r.ReceivedAt)) {
			return false
		}
		if r.Condition != nil && *r.Condition != "damaged" && *r.Condition != "different_item" &&
			*r.Condition != "apparently_intact" && *r.Condition != "inconclusive" {
			return false
		}
	}
	if f.Stage != nil && *f.Stage != "withdrawn" && *f.Stage != "offered" && *f.Stage != "assigned" &&
		*f.Stage != "authorized" && *f.Stage != "picked_up" && *f.Stage != "delivered" {
		return false
	}
	if f.CaptainId != nil && !httpapi.ValidSafeID(*f.CaptainId) {
		return false
	}
	for i, event := range f.Events {
		if !httpapi.ValidSafeID(event.Revision) || !httpapi.ValidSafeID(event.ActorId) ||
			!httpapi.ValidTextField(event.Action, 64) || event.RecordedAt.IsZero() ||
			(i > 0 && f.Events[i-1].Revision <= event.Revision) {
			return false
		}
	}
	return true
}

func validResponsibilityReview(r httpapi.SupportResponsibilityReview, caseID, order int64, item *int64) bool {
	return httpapi.ValidSafeID(r.Id) && r.CaseId == caseID && httpapi.ValidSafeID(r.Revision) &&
		httpapi.ValidSafeID(r.ActorId) && r.Proposal.Valid() && httpapi.ValidTextField(r.Reason, 1000) &&
		evidenceVersionPattern.MatchString(r.EvidenceVersion) && !r.CreatedAt.IsZero() &&
		validResponsibilityEvidence(r.Evidence, order, item)
}

func (s Support) ReadOperatorSupportResponsibility(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ReadOperatorSupportResponsibilityParams) {
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	before, ok := cursor(r, p.Before)
	if !ok || !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ReadResponsibility(r.Context(), queries.ReadResponsibilityParams{Subject: subject, Target: id, BeforeRevision: before})
	respond(w, raw, err, func(p httpapi.SupportResponsibilityPage) bool {
		if p.CaseId != id || !httpapi.ValidSafeID(p.OrderId) || (p.ItemId != nil && !httpapi.ValidSafeID(*p.ItemId)) ||
			p.CurrentRevision < 0 || p.CurrentRevision > 9007199254740991 || !evidenceVersionPattern.MatchString(p.EvidenceVersion) ||
			!validResponsibilityEvidence(p.Evidence, p.OrderId, p.ItemId) ||
			p.Items == nil || len(p.Items) > 10 || (p.More && len(p.Items) != 10) {
			return false
		}
		if (!before.Valid && p.CurrentRevision > 0 && (len(p.Items) == 0 || p.Items[0].Revision != p.CurrentRevision)) ||
			(p.CurrentRevision == 0 && len(p.Items) != 0) {
			return false
		}
		for i, item := range p.Items {
			if !validResponsibilityReview(item, id, p.OrderId, p.ItemId) || item.Revision > p.CurrentRevision ||
				(before.Valid && item.Revision >= before.Int64) ||
				(i > 0 && p.Items[i-1].Revision != item.Revision+1) {
				return false
			}
		}
		return true
	})
}

func (s Support) RecordOperatorSupportResponsibility(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 8192,
		[]string{"requestId", "expectedRevision", "evidenceVersion", "proposal", "reason", "referred"}, nil)
	expected, valid := httpapi.ParseStrictInt64(f["expectedRevision"], 0, 9007199254740990)
	keyText, _ := f["requestId"].(string)
	key, keyOK := requestKey(keyText)
	version, _ := f["evidenceVersion"].(string)
	proposal, _ := f["proposal"].(string)
	reason, _ := f["reason"].(string)
	referred, referredOK := f["referred"].(bool)
	if !ok || !valid || !keyOK || !evidenceVersionPattern.MatchString(version) ||
		!httpapi.SupportResponsibilityCommandProposal(proposal).Valid() || !httpapi.ValidTextField(reason, 1000) || !referredOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.WriteResponsibility(r.Context(), queries.WriteResponsibilityParams{
		Subject: subject, Target: id, RequestKey: key, Expected: expected, Version: version,
		Proposal: proposal, Reason: reason, Referred: referred,
	})
	respond(w, raw, err, func(review httpapi.SupportResponsibilityReview) bool {
		return review.CaseId == id && httpapi.ValidSafeID(review.Evidence.Commerce.Order.Id) &&
			validResponsibilityReview(review, id, review.Evidence.Commerce.Order.Id, nil) &&
			review.Revision == expected+1 && review.EvidenceVersion == version &&
			string(review.Proposal) == proposal && review.Reason == reason && review.Referred == referred
	})
}

func (s Support) ListOperatorSupportResponsibilityQueue(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorSupportResponsibilityQueueParams) {
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	before, ok := cursor(r, p.Before)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ResponsibilityQueue(r.Context(), queries.ResponsibilityQueueParams{Subject: subject, BeforeID: before})
	respond(w, raw, err, func(page httpapi.SupportResponsibilityQueue) bool {
		if page.Items == nil || len(page.Items) > 50 || (page.More && len(page.Items) != 50) {
			return false
		}
		for i, item := range page.Items {
			if !httpapi.ValidSafeID(item.Id) || !httpapi.ValidSafeID(item.CaseId) || !httpapi.ValidSafeID(item.OrderId) ||
				!httpapi.ValidSafeID(item.Revision) || !item.Proposal.Valid() || item.CreatedAt.IsZero() ||
				(p.Before != nil && item.Id >= *p.Before) || (i > 0 && page.Items[i-1].Id <= item.Id) {
				return false
			}
		}
		return true
	})
}
