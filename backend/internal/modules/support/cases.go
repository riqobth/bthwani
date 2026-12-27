package support

import (
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validCase(c httpapi.SupportCase) bool {
	return httpapi.ValidSafeID(c.Id) &&
		httpapi.ValidSafeID(c.OrderId) &&
		httpapi.ValidSafeID(c.LatestMessageId) &&
		(c.Resolution == nil || (c.State == httpapi.SupportCaseStateResolved && httpapi.ValidTextField(*c.Resolution, 1000))) &&
		c.State.Valid() && !c.CreatedAt.IsZero() && httpapi.ValidTextField(c.Subject, 120)
}

func validMessage(m httpapi.SupportMessage) bool {
	return httpapi.ValidSafeID(m.Id) && m.Role.Valid() && !m.CreatedAt.IsZero() && httpapi.ValidTextField(m.Body, 1000)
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
