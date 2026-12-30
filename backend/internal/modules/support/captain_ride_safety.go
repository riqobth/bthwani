package support

import (
	"net/http"

	openapiTypes "github.com/oapi-codegen/runtime/types"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func captainCase(c httpapi.SupportCase) bool {
	return validCase(c) && c.ReporterRole != nil && *c.ReporterRole == httpapi.SupportCaseReporterRoleCaptain
}

func (s Support) ListCaptainRideSupportCases(w http.ResponseWriter, r *http.Request, p httpapi.ListCaptainRideSupportCasesParams) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	before, ok := cursor(r, p.Before)
	if !ok || len(r.URL.Query()["rideId"]) > 1 || (p.RideId != nil && !httpapi.ValidSafeID(*p.RideId)) {
		httpapi.WriteError(w, 400)
		return
	}
	var ride pgtype.Int8
	if p.RideId != nil {
		ride = pgtype.Int8{Int64: *p.RideId, Valid: true}
	}
	raw, err := s.queries.ListCaptainRideCases(r.Context(), queries.ListCaptainRideCasesParams{Subject: subject, Ride: ride, BeforeID: before})
	respond(w, raw, err, func(page httpapi.SupportCaseList) bool {
		if page.Items == nil || len(page.Items) > 50 || (page.More && len(page.Items) != 50) {
			return false
		}
		for i, c := range page.Items {
			if !captainCase(c) || (p.RideId != nil && *c.RideId != *p.RideId) || (p.Before != nil && c.LatestMessageId >= *p.Before) || (i > 0 && page.Items[i-1].LatestMessageId <= c.LatestMessageId) {
				return false
			}
		}
		return true
	})
}

func (s Support) CreateCaptainRideSupportCase(w http.ResponseWriter, r *http.Request) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	if !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStrictObjectFieldsWithOptional(r.Body, 8192, []string{"rideId", "requestId", "subject", "body"}, nil)
	ride, valid := httpapi.ParseStrictInt64(fields["rideId"], 1, 9007199254740991)
	keyText, _ := fields["requestId"].(string)
	key, keyOK := requestKey(keyText)
	title, _ := fields["subject"].(string)
	body, _ := fields["body"].(string)
	if !ok || !valid || !keyOK || !httpapi.ValidTextField(title, 120) || !httpapi.ValidTextField(body, 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.CreateCaptainRideCase(r.Context(), queries.CreateCaptainRideCaseParams{Subject: subject, Ride: ride, RequestKey: key, Title: title, Message: body})
	respond(w, raw, err, func(c httpapi.SupportCase) bool { return captainCase(c) && *c.RideId == ride && c.Subject == title })
}

func (s Support) ReadCaptainRideSupportCase(w http.ResponseWriter, r *http.Request, id int64, p httpapi.ReadCaptainRideSupportCaseParams) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	before, ok := cursor(r, p.Before)
	if !ok || !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ReadCaptainRideCase(r.Context(), queries.ReadCaptainRideCaseParams{Subject: subject, Target: id, BeforeID: before})
	respond(w, raw, err, func(page httpapi.SupportCasePage) bool {
		if !captainCase(page.Case) || page.Case.Id != id || page.WarrantyPolicy != nil || page.Items == nil || len(page.Items) > 50 || (page.More && len(page.Items) != 50) {
			return false
		}
		if (p.Before == nil || *p.Before > page.Case.LatestMessageId) && (len(page.Items) == 0 || page.Items[0].Id != page.Case.LatestMessageId) {
			return false
		}
		for i, m := range page.Items {
			if !validMessage(m) || m.Role == httpapi.SupportMessageRoleCustomer || m.Id > page.Case.LatestMessageId || (p.Before != nil && m.Id >= *p.Before) || (i > 0 && page.Items[i-1].Id <= m.Id) {
				return false
			}
		}
		return true
	})
}

func (s Support) ReplyCaptainRideSupportCase(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	fields, ok := httpapi.DecodeStringFields(r.Body, 8192, "requestId", "body")
	key, keyOK := requestKey(fields["requestId"])
	if !ok || !keyOK || !httpapi.ValidTextField(fields["body"], 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ReplyCaptainRideCase(r.Context(), queries.ReplyCaptainRideCaseParams{Subject: subject, Target: id, RequestKey: key, Message: fields["body"]})
	respond(w, raw, err, func(m httpapi.SupportMessage) bool {
		return validMessage(m) && m.Role == httpapi.SupportMessageRoleCaptain && m.Body == fields["body"]
	})
}

func (s Support) ReadCaptainRideSupportCaseRequest(w http.ResponseWriter, r *http.Request, id openapiTypes.UUID) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	key, keyOK := requestKey(id.String())
	if !keyOK {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.CaptainRideCaseByRequest(r.Context(), queries.CaptainRideCaseByRequestParams{Subject: subject, RequestKey: key})
	respond(w, raw, err, func(c httpapi.SupportCase) bool { return captainCase(c) })
}

func (s Support) ReadCaptainRideSupportReplyRequest(w http.ResponseWriter, r *http.Request, id int64, requestID openapiTypes.UUID) {
	subject, ok := s.subject(w, r, false)
	if !ok {
		return
	}
	key, keyOK := requestKey(requestID.String())
	if !keyOK || !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.CaptainRideReplyByRequest(r.Context(), queries.CaptainRideReplyByRequestParams{Subject: subject, Target: id, RequestKey: key})
	respond(w, raw, err, func(m httpapi.SupportMessage) bool {
		return validMessage(m) && m.Role == httpapi.SupportMessageRoleCaptain
	})
}
