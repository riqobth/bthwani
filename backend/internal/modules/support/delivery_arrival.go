package support

import (
	"encoding/json"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/support/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (s Support) ContactDeliveryArrival(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := s.subject(w, r, true)
	if !ok {
		return
	}
	fields, valid := httpapi.DecodeObjectFields(r.Body, 4096, "requestId", "message")
	key, keyOK := fields["requestId"].(string)
	message, messageOK := fields["message"].(string)
	request, err := uuid.Parse(key)
	if !httpapi.ValidSafeID(id) || !httpapi.ValidJSONContentType(r) || !valid || !keyOK || err != nil || request == uuid.Nil ||
		request.String() != key || !messageOK || message == "" || !httpapi.ValidTextField(message, 1000) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := s.queries.ContactDeliveryArrival(r.Context(), queries.ContactDeliveryArrivalParams{
		Subject: subject, Target: id, RequestID: pgtype.UUID{Bytes: request, Valid: true}, Message: message,
	})
	respond(w, raw, err, func(b []byte) bool {
		var a httpapi.DeliveryArrival
		return json.Unmarshal(b, &a) == nil && a.OrderId == id && a.ContactCaseId != nil && httpapi.ValidSafeID(*a.ContactCaseId)
	})
}
