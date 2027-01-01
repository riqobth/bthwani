package support

import (
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	openapiTypes "github.com/oapi-codegen/runtime/types"

	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func validCase(c httpapi.SupportCase) bool {
	return httpapi.ValidSafeID(c.Id) &&
		(c.ReporterRole == nil || (*c.ReporterRole == httpapi.SupportCaseReporterRoleCaptain && c.RideId != nil)) &&
		((c.OrderId != nil && httpapi.ValidSafeID(*c.OrderId) && c.ProductReport == nil && c.RideId == nil) ||
			(c.OrderId == nil && c.RideId != nil && httpapi.ValidSafeID(*c.RideId) && c.ProductReport == nil &&
				c.WarrantyItemId == nil && c.WarrantyPolicyRevision == nil) ||
			(c.OrderId == nil && c.RideId == nil && c.ProductReport != nil && httpapi.ValidProductReportSnapshot(*c.ProductReport) &&
				c.WarrantyItemId == nil && c.WarrantyPolicyRevision == nil)) &&
		httpapi.ValidSafeID(c.LatestMessageId) &&
		(c.WarrantyItemId == nil && c.WarrantyPolicyRevision == nil ||
			c.WarrantyItemId != nil && httpapi.ValidSafeID(*c.WarrantyItemId) &&
				c.WarrantyPolicyRevision != nil && *c.WarrantyPolicyRevision >= 0 && *c.WarrantyPolicyRevision <= 9007199254740991) &&
		(c.Resolution == nil || (c.State == httpapi.SupportCaseStateResolved && httpapi.ValidTextField(*c.Resolution, 1000))) &&
		c.State.Valid() && !c.CreatedAt.IsZero() && httpapi.ValidTextField(c.Subject, 120)
}

func validMessage(m httpapi.SupportMessage) bool {
	return httpapi.ValidSafeID(m.Id) && m.Role.Valid() && !m.CreatedAt.IsZero() && httpapi.ValidTextField(m.Body, 1000)
}

func (s Support) list(w http.ResponseWriter, r *http.Request, operator bool, before *int64, state string, order *int64, service *string) {
	subject, ok := s.subject(w, r, operator)
	if !ok {
		return
	}
	cut, ok := cursor(r, before)
	if !ok || len(r.URL.Query()["orderId"]) > 1 || (order != nil && !httpapi.ValidSafeID(*order)) {
		httpapi.WriteError(w, 400)
		return
	}
	var raw []byte
	var err error
	if service != nil && (!operator || order != nil || len(r.URL.Query()["service"]) != 1 ||
		(*service != "shopping" && *service != "rides")) {
		httpapi.WriteError(w, 400)
		return
	}
	if operator {
		if len(r.URL.Query()["state"]) > 1 || (state != "all" && state != "open" && state != "resolved" && state != "escalated") {
			httpapi.WriteError(w, 400)
			return
		}
		if service != nil {
			raw, err = s.queries.OperatorServiceQueue(r.Context(), queries.OperatorServiceQueueParams{
				Subject: subject, BeforeID: cut, FilterState: state, Service: *service,
			})
		} else if order != nil {
			raw, err = s.queries.OperatorOrderQueue(r.Context(), queries.OperatorOrderQueueParams{Subject: subject, BeforeID: cut, TargetOrder: *order, FilterState: state})
		} else {
			raw, err = s.queries.OperatorQueue(r.Context(), queries.OperatorQueueParams{Subject: subject, BeforeID: cut, FilterState: state})
		}
	} else {
		var target pgtype.Int8
		if order != nil {
			target = pgtype.Int8{Int64: *order, Valid: true}
		}
		raw, err = s.queries.ListCustomerCases(r.Context(), queries.ListCustomerCasesParams{Subject: subject, BeforeID: cut, TargetOrder: target})
	}
	respond(w, raw, err, func(p httpapi.SupportCaseList) bool {
		if p.Items == nil || len(p.Items) > 50 || (p.More && len(p.Items) != 50) {
			return false
		}
		for i, c := range p.Items {
			if service != nil && ((*service == "rides") != (c.RideId != nil)) {
				return false
			}
			if !validCase(c) || (!operator && c.ReporterRole != nil) || (order != nil && (c.OrderId == nil || *c.OrderId != *order)) || (operator && state != "all" && ((state == "escalated" && c.State != httpapi.SupportCaseStateOpen) || (state != "escalated" && string(c.State) != state))) || (before != nil && c.LatestMessageId >= *before) || (i > 0 && p.Items[i-1].LatestMessageId <= c.LatestMessageId) {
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
		if !validCase(p.Case) || (!operator && p.Case.ReporterRole != nil) || p.Case.Id != id || p.Items == nil || len(p.Items) > 50 || (p.More && len(p.Items) != 50) {
			return false
		}
		if p.Case.WarrantyPolicyRevision != nil && *p.Case.WarrantyPolicyRevision > 0 {
			if p.WarrantyPolicy == nil || p.WarrantyPolicy.Kind != httpapi.Warranty ||
				p.WarrantyPolicy.Status != httpapi.StorePageStatusPublished ||
				p.WarrantyPolicy.Revision != *p.Case.WarrantyPolicyRevision {
				return false
			}
		} else if p.WarrantyPolicy != nil {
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
	f, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 8192, []string{"requestId", "subject", "body"}, []string{"orderId", "rideId", "warrantyItemId"})
	_, hasOrder := f["orderId"]
	_, hasRide := f["rideId"]
	target := f["orderId"]
	if hasRide {
		target = f["rideId"]
	}
	id, valid := httpapi.ParseStrictInt64(target, 1, 9007199254740991)
	keyText, _ := f["requestId"].(string)
	key, keyOK := requestKey(keyText)
	title, _ := f["subject"].(string)
	body, _ := f["body"].(string)
	if !ok || hasOrder == hasRide || !valid || !keyOK || !httpapi.ValidTextField(title, 120) || !httpapi.ValidTextField(body, 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	var item pgtype.Int8
	if raw, found := f["warrantyItemId"]; found {
		if hasRide {
			httpapi.WriteError(w, 400)
			return
		}
		id, valid := httpapi.ParseStrictInt64(raw, 1, 9007199254740991)
		if !valid {
			httpapi.WriteError(w, 400)
			return
		}
		item = pgtype.Int8{Int64: id, Valid: true}
	}
	var raw []byte
	var err error
	if hasRide {
		raw, err = s.queries.CreateRideCase(r.Context(), queries.CreateRideCaseParams{Subject: subject, TargetRide: id, RequestKey: key, Title: title, Message: body})
	} else {
		raw, err = s.queries.CreateCase(r.Context(), queries.CreateCaseParams{Subject: subject, TargetOrder: id, RequestKey: key, Title: title, Message: body, Item: item})
	}
	respond(w, raw, err, func(c httpapi.SupportCase) bool {
		return validCase(c) && (hasOrder && c.OrderId != nil && *c.OrderId == id || hasRide && c.RideId != nil && *c.RideId == id) && c.Subject == title &&
			(item.Valid && c.WarrantyItemId != nil && *c.WarrantyItemId == item.Int64 || !item.Valid && c.WarrantyItemId == nil)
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
	s.list(w, r, false, p.Before, "all", p.OrderId, nil)
}

func (s Support) ListOperatorSupportCases(w http.ResponseWriter, r *http.Request, p httpapi.ListOperatorSupportCasesParams) {
	state := "all"
	if p.State != nil {
		state = string(*p.State)
	}
	var service *string
	if p.Service != nil {
		value := string(*p.Service)
		service = &value
	}
	s.list(w, r, true, p.Before, state, p.OrderId, service)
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

func (s Support) CreateCustomerProductReport(w http.ResponseWriter, r *http.Request) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	f, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 8192, []string{"offerId", "requestId", "body", "version"}, nil)
	offer, valid := httpapi.ParseStrictInt64(f["offerId"], 1, 9007199254740991)
	keyText, _ := f["requestId"].(string)
	key, keyOK := requestKey(keyText)
	body, _ := f["body"].(string)
	version, _ := f["version"].(string)
	if !httpapi.ValidProductReportVersion(version) || !ok || !valid || !keyOK || !httpapi.ValidTextField(body, 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.CreateProductReport(r.Context(), queries.CreateProductReportParams{
		Subject: subject, Offer: offer, RequestKey: key, Version: version, Message: body})
	respond(w, raw, err, func(c httpapi.SupportCase) bool {
		return validCase(c) && c.ProductReport != nil && c.ProductReport.OfferId == offer && c.Subject == "بلاغ عن بيانات المنتج"
	})
}

func (s Support) PrepareCustomerProductReport(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.PrepareProductReport(r.Context(), queries.PrepareProductReportParams{Subject: subject, Offer: id})
	respond(w, raw, err, func(p httpapi.ProductReportPreparation) bool {
		return p.Report.OfferId == id && httpapi.ValidProductReportSnapshot(p.Report) && httpapi.ValidProductReportVersion(p.Version)
	})
}

func (s Support) ReadCustomerProductReportRequest(w http.ResponseWriter, r *http.Request, requestID openapiTypes.UUID) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	key, ok := requestKey(requestID.String())
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ProductReportByRequest(r.Context(), queries.ProductReportByRequestParams{Subject: subject, RequestKey: key})
	respond(w, raw, err, func(c httpapi.SupportCase) bool {
		return validCase(c) && c.ProductReport != nil
	})
}

func (s Support) ReadCustomerRideCaseRequest(w http.ResponseWriter, r *http.Request, requestID openapiTypes.UUID) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	key, ok := requestKey(requestID.String())
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.RideCaseByRequest(r.Context(), queries.RideCaseByRequestParams{Subject: subject, RequestKey: key})
	respond(w, raw, err, func(c httpapi.SupportCase) bool {
		return validCase(c) && c.RideId != nil
	})
}
