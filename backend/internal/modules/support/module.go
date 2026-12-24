package support

import (
	"bytes"
	"encoding/json"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type guard func(http.ResponseWriter, *http.Request) (uuid.UUID, bool)
type Support struct {
	queries            *queries.Queries
	customer, operator guard
}

func New(db *pgxpool.Pool, customer, operator guard) *Support {
	return &Support{queries: queries.New(db), customer: customer, operator: operator}
}
func (s Support) subject(w http.ResponseWriter, r *http.Request, operator bool) (pgtype.UUID, bool) {
	g := s.customer
	if operator {
		g = s.operator
	}
	id, ok := g(w, r)
	return pgtype.UUID{Bytes: id, Valid: ok}, ok
}
func respond[T any](w http.ResponseWriter, raw []byte, err error, valid func(T) bool) {
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	switch string(raw) {
	case "400":
		httpapi.WriteError(w, 400)
		return
	case "404":
		httpapi.WriteError(w, 404)
		return
	case "409":
		httpapi.WriteError(w, 409)
		return
	}
	var result T
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	if !json.Valid(raw) || decoder.Decode(&result) != nil || !valid(result) {
		httpapi.WriteError(w, 503)
		return
	}
	// Serialize the validated contract projection, never the raw database JSON.
	httpapi.WriteJSON(w, 200, result)
}
func validCase(c httpapi.SupportCase) bool {
	return httpapi.ValidSafeID(c.Id) && httpapi.ValidSafeID(c.OrderId) && httpapi.ValidSafeID(c.LatestMessageId) && (c.Resolution == nil || (c.State == httpapi.SupportCaseStateResolved && httpapi.ValidTextField(*c.Resolution, 1000))) && c.State.Valid() && !c.CreatedAt.IsZero() && httpapi.ValidTextField(c.Subject, 120)
}
func validMessage(m httpapi.SupportMessage) bool {
	return httpapi.ValidSafeID(m.Id) && m.Role.Valid() && !m.CreatedAt.IsZero() && httpapi.ValidTextField(m.Body, 1000)
}
func cursor(r *http.Request, before *int64) (pgtype.Int8, bool) {
	if len(r.URL.Query()["before"]) > 1 || (before != nil && !httpapi.ValidSafeID(*before)) {
		return pgtype.Int8{}, false
	}
	if before == nil {
		return pgtype.Int8{}, true
	}
	return pgtype.Int8{Int64: *before, Valid: true}, true
}
func (s Support) list(w http.ResponseWriter, r *http.Request, operator bool, before *int64, state string, order *int64) {
	subject, ok := s.subject(w, r, operator)
	if !ok {
		return
	}
	cut, ok := cursor(r, before)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	var raw []byte
	var err error
	if operator {
		if len(r.URL.Query()["state"]) > 1 || len(r.URL.Query()["orderId"]) > 1 ||
			(order != nil && !httpapi.ValidSafeID(*order)) || (state != "all" && state != "open" && state != "resolved" && state != "escalated") {
			httpapi.WriteError(w, 400)
			return
		}
		if order != nil {
			raw, err = s.queries.OperatorOrderQueue(r.Context(), queries.OperatorOrderQueueParams{Subject: subject, BeforeID: cut, TargetOrder: *order, FilterState: state})
		} else {
			raw, err = s.queries.OperatorQueue(r.Context(), queries.OperatorQueueParams{Subject: subject, BeforeID: cut, FilterState: state})
		}
	} else {
		raw, err = s.queries.ListCases(r.Context(), queries.ListCasesParams{Subject: subject, AsOperator: false, BeforeID: cut})
	}
	respond(w, raw, err, func(p httpapi.SupportCaseList) bool {
		if p.Items == nil || len(p.Items) > 50 || (p.More && len(p.Items) != 50) {
			return false
		}
		for i, c := range p.Items {
			if !validCase(c) || (order != nil && c.OrderId != *order) || (operator && state != "all" && ((state == "escalated" && c.State != httpapi.SupportCaseStateOpen) || (state != "escalated" && string(c.State) != state))) || (before != nil && c.LatestMessageId >= *before) || (i > 0 && p.Items[i-1].LatestMessageId <= c.LatestMessageId) {
				return false
			}
		}
		return true
	})
}
func (s Support) read(w http.ResponseWriter, r *http.Request, operator bool, id int64, before *int64) {
	subject, ok := s.subject(w, r, operator)
	if !ok {
		return
	}
	cut, ok := cursor(r, before)
	if !ok || !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ReadCase(r.Context(), queries.ReadCaseParams{Subject: subject, AsOperator: operator, Target: id, BeforeID: cut})
	respond(w, raw, err, func(p httpapi.SupportCasePage) bool {
		if !validCase(p.Case) || p.Case.Id != id || p.Items == nil || len(p.Items) > 50 || (p.More && len(p.Items) != 50) {
			return false
		}
		// The latest message must appear whenever the cursor includes it.
		if (before == nil || *before > p.Case.LatestMessageId) &&
			(len(p.Items) == 0 || p.Items[0].Id != p.Case.LatestMessageId) {
			return false
		}
		for i, m := range p.Items {
			if !validMessage(m) || m.Id > p.Case.LatestMessageId || (before != nil && m.Id >= *before) || (i > 0 && p.Items[i-1].Id <= m.Id) {
				return false
			}
		}
		return true
	})
}
func requestKey(s string) (pgtype.UUID, bool) {
	k, err := uuid.Parse(s)
	if err != nil || k == uuid.Nil || k.String() != s {
		return pgtype.UUID{}, false
	}
	return pgtype.UUID{Bytes: k, Valid: true}, true
}
func (s Support) CreateCustomerSupportCase(w http.ResponseWriter, r *http.Request) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeObjectFields(r.Body, 8192, "orderId", "requestId", "subject", "body")
	order, valid := httpapi.ParseStrictInt64(f["orderId"], 1, 9007199254740991)
	keyText, _ := f["requestId"].(string)
	key, keyOK := requestKey(keyText)
	title, _ := f["subject"].(string)
	body, _ := f["body"].(string)
	if !ok || !valid || !keyOK || !httpapi.ValidTextField(title, 120) || !httpapi.ValidTextField(body, 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.CreateCase(r.Context(), queries.CreateCaseParams{Subject: subject, TargetOrder: order, RequestKey: key, Title: title, Message: body})
	respond(w, raw, err, func(c httpapi.SupportCase) bool {
		return validCase(c) && c.OrderId == order && c.Subject == title
	})
}
func (s Support) reply(w http.ResponseWriter, r *http.Request, operator bool, id int64) {
	subject, ok := s.subject(w, r, operator)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStringFields(r.Body, 8192, "requestId", "body")
	key, keyOK := requestKey(f["requestId"])
	if !ok || !keyOK || !httpapi.ValidTextField(f["body"], 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ReplyCase(r.Context(), queries.ReplyCaseParams{Subject: subject, AsOperator: operator, Target: id, RequestKey: key, Message: f["body"]})
	role := httpapi.SupportMessageRoleCustomer
	if operator {
		role = httpapi.SupportMessageRoleOperator
	}
	respond(w, raw, err, func(m httpapi.SupportMessage) bool {
		return validMessage(m) && m.Role == role && m.Body == f["body"]
	})
}
func (s Support) ListCustomerSupportCases(w http.ResponseWriter, r *http.Request, p httpapi.ListCustomerSupportCasesParams) {
	s.list(w, r, false, p.Before, "all", nil)
}
func (s Support) ListOperatorSupportCases(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorSupportCasesParams) {
	state := "all"
	if p.State != nil {
		state = string(*p.State)
	}
	s.list(w, r, true, p.Before, state, p.OrderId)
}
func (s Support) ReadCustomerSupportCase(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ReadCustomerSupportCaseParams) {
	s.read(w, r, false, id, p.Before)
}
func (s Support) ReadOperatorSupportCase(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ReadOperatorSupportCaseParams) {
	s.read(w, r, true, id, p.Before)
}
func (s Support) ReplyCustomerSupportCase(w http.ResponseWriter, r *http.Request, id int64) {
	s.reply(w, r, false, id)
}
func (s Support) ReplyOperatorSupportCase(w http.ResponseWriter, r *http.Request, id int64) {
	s.reply(w, r, true, id)
}
func (s Support) ResolveOperatorSupportCase(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, valid := httpapi.DecodeStringFields(r.Body, 8192, "explanation")
	if !valid || !httpapi.ValidTextField(fields["explanation"], 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ResolveCase(r.Context(), queries.ResolveCaseParams{Subject: subject, Target: id, Explanation: fields["explanation"]})
	respond(w, raw, err, func(c httpapi.SupportCase) bool {
		return validCase(c) && c.Id == id && c.State == httpapi.SupportCaseStateResolved &&
			c.Resolution != nil && *c.Resolution == fields["explanation"]
	})
}

func validNote(n httpapi.SupportNote) bool {
	return httpapi.ValidSafeID(n.Id) && !n.CreatedAt.IsZero() && httpapi.ValidTextField(n.Body, 1000)
}
func (s Support) ListOperatorSupportNotes(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ListOperatorSupportNotesParams) {
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	cut, ok := cursor(r, p.Before)
	if !ok || !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ReadNotes(r.Context(), queries.ReadNotesParams{Subject: subject, Target: id, BeforeID: cut})
	respond(w, raw, err, func(page httpapi.SupportNotePage) bool {
		if page.Items == nil || len(page.Items) > 50 || (page.More && len(page.Items) != 50) {
			return false
		}
		for i, n := range page.Items {
			if !validNote(n) || (p.Before != nil && n.Id >= *p.Before) || (i > 0 && page.Items[i-1].Id <= n.Id) {
				return false
			}
		}
		return true
	})
}
func (s Support) AddOperatorSupportNote(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStringFields(r.Body, 8192, "requestId", "body")
	key, keyOK := requestKey(f["requestId"])
	if !ok || !keyOK || !httpapi.ValidTextField(f["body"], 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.AddNote(r.Context(), queries.AddNoteParams{Subject: subject, Target: id, RequestKey: key, Message: f["body"]})
	respond(w, raw, err, func(n httpapi.SupportNote) bool {
		return validNote(n) && n.Body == f["body"]
	})
}

func (s Support) ListCustomerSupportNotifications(w http.ResponseWriter, r *http.Request, p httpapi.ListCustomerSupportNotificationsParams) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	cut, ok := cursor(r, p.Before)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.UnreadNotifications(r.Context(), queries.UnreadNotificationsParams{Subject: subject, BeforeID: cut})
	respond(w, raw, err, func(page httpapi.SupportNotificationPage) bool {
		if page.Items == nil || len(page.Items) > 50 || (page.More && len(page.Items) != 50) {
			return false
		}
		for i, n := range page.Items {
			if !httpapi.ValidSafeID(n.Id) || !httpapi.ValidSafeID(n.CaseId) || !n.Kind.Valid() || n.CreatedAt.IsZero() || (p.Before != nil && n.Id >= *p.Before) || (i > 0 && page.Items[i-1].Id <= n.Id) {
				return false
			}
		}
		return true
	})
}
func (s Support) ReadCustomerSupportNotification(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	status, err := s.queries.ReadNotification(r.Context(), queries.ReadNotificationParams{Subject: subject, Target: id})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if status != 200 {
		if status == 404 {
			httpapi.WriteError(w, 404)
		} else {
			httpapi.WriteError(w, 503)
		}
		return
	}
	httpapi.WriteJSON(w, 200, httpapi.SupportNotificationRead{Id: id})
}

func (s Support) ListCustomerSupportNotificationHistory(w http.ResponseWriter, r *http.Request, p httpapi.ListCustomerSupportNotificationHistoryParams) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	cut, ok := cursor(r, p.Before)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.NotificationHistory(r.Context(), queries.NotificationHistoryParams{Subject: subject, BeforeID: cut})
	respond(w, raw, err, func(page httpapi.SupportNotificationHistoryPage) bool {
		if page.Items == nil || len(page.Items) > 50 || (page.More && len(page.Items) != 50) {
			return false
		}
		for i, n := range page.Items {
			if !httpapi.ValidSafeID(n.Id) || !httpapi.ValidSafeID(n.CaseId) || !n.Kind.Valid() || n.CreatedAt.IsZero() || (p.Before != nil && n.Id >= *p.Before) || (i > 0 && page.Items[i-1].Id <= n.Id) {
				return false
			}
		}
		return true
	})
}

func validEscalation(e httpapi.SupportEscalation) bool {
	return httpapi.ValidSafeID(e.CaseId) && httpapi.ValidSafeID(e.ActorId) &&
		!e.CreatedAt.IsZero() && httpapi.ValidTextField(e.Reason, 1000)
}
func (s Support) ReadOperatorSupportEscalation(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ReadEscalation(r.Context(), queries.ReadEscalationParams{Subject: subject, Target: id})
	respond(w, raw, err, func(e httpapi.SupportEscalation) bool {
		return validEscalation(e) && e.CaseId == id
	})
}
func (s Support) EscalateOperatorSupportCase(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStringFields(r.Body, 8192, "requestId", "reason")
	key, keyOK := requestKey(f["requestId"])
	if !ok || !keyOK || !httpapi.ValidTextField(f["reason"], 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.Escalate(r.Context(), queries.EscalateParams{Subject: subject, Target: id, RequestKey: key, Reason: f["reason"]})
	respond(w, raw, err, func(e httpapi.SupportEscalation) bool {
		return validEscalation(e) && e.CaseId == id && e.Reason == f["reason"]
	})
}
