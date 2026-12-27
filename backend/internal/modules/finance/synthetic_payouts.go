package finance

import (
	"encoding/json"
	"net/http"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func payoutUUID(id uuid.UUID) pgtype.UUID {
	return pgtype.UUID{Bytes: id, Valid: true}
}

func writePayoutReceipt(w http.ResponseWriter, receipt []byte, err error) {
	if err != nil {
		writeWalletOwnershipError(w, err)
		return
	}
	if len(receipt) == 0 || string(receipt) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	httpapi.WriteJSON(w, 200, json.RawMessage(receipt))
}
