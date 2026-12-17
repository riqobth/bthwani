package finance

import (
	"encoding/json"
	"net/http"

	"github.com/jackc/pgx/v5/pgtype"
	financequeries "github.com/riqobth/bthwani/backend/internal/modules/finance/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a Finance) ListUnsettledOrders(w http.ResponseWriter, r *http.Request) {
	if _, ok := a.requireOperator(w, r); !ok {
		return
	}
	rows, err := a.queries.ListUnsettledOrders(r.Context())
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	out := make([]httpapi.UnsettledOrder, 0, len(rows))
	for _, v := range rows {
		var rate *int32
		if v.CommissionBps.Valid {
			value := v.CommissionBps.Int32
			rate = &value
		}
		out = append(out, httpapi.UnsettledOrder{
			OrderId:       v.OrderID,
			StoreId:       v.StoreID,
			Currency:      v.Currency,
			TotalMinor:    v.TotalMinor,
			CommissionBps: rate,
		})
	}
	httpapi.WriteJSON(w, 200, out)
}

// GetOrderSettlement reads only the canonical committed journal entry.

func (a Finance) GetOrderSettlement(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.ReadOrderSettlement(r.Context(), financequeries.ReadOrderSettlementParams{
		OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true}, TargetOrder: id,
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var receipt httpapi.LedgerEntrySummary
	if json.Unmarshal(raw, &receipt) != nil || receipt.ReferenceId != id ||
		string(receipt.ReferenceType) != "order_settle" || !httpapi.ValidSafeID(receipt.EntryId) {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, receipt)
}

func (a Finance) SettleOrderByPolicy(w http.ResponseWriter, r *http.Request, id int64) {
	subject, ok := a.requireOperator(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) {
		httpapi.WriteError(w, 400)
		return
	}
	entryID, err := a.queries.SettleOrderByPolicy(r.Context(), financequeries.SettleOrderByPolicyParams{
		OperatorSubject: pgtype.UUID{Bytes: subject, Valid: true},
		TargetOrder:     id,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case entryID == -2:
		httpapi.WriteError(w, 403)
	case entryID == -3:
		httpapi.WriteError(w, 400)
	case entryID == 0:
		httpapi.WriteError(w, 404)
	case entryID < 0:
		httpapi.WriteError(w, 409)
	default:
		a.respondLedgerEntry(w, r, entryID)
	}
}

func (a Finance) SettleStoreOrder(w http.ResponseWriter, r *http.Request, id int64, orderId int64) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || !httpapi.ValidSafeID(orderId) || !httpapi.ValidJSONContentType(r) {
		httpapi.WriteError(w, 400)
		return
	}
	bps, ok := decodeOrderSettle(r.Body)
	if !ok {
		httpapi.WriteError(w, 400)
		return
	}
	entryID, err := a.queries.SettleCompletedOrder(r.Context(), financequeries.SettleCompletedOrderParams{
		Subject:       pgtype.UUID{Bytes: subject, Valid: true},
		TargetStore:   id,
		TargetOrder:   orderId,
		CommissionBps: bps,
	})
	switch {
	case err != nil:
		httpapi.WriteError(w, 503)
	case entryID == -3:
		httpapi.WriteError(w, 400)
	case entryID == 0:
		httpapi.WriteError(w, 404)
	case entryID < 0:
		httpapi.WriteError(w, 409)
	default:
		a.respondLedgerEntry(w, r, entryID)
	}
}
