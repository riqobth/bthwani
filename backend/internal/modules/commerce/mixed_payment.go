package commerce

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func mixedTenderRequested(r *http.Request) bool {
	if r == nil {
		return false
	}
	values := r.Header.Values("X-BTHWANI-Mixed-Tender")
	return len(values) == 1 && values[0] == "v1"
}

func attachPaymentSplit(order *httpapi.Order, data []byte) error {
	if len(data) == 0 || string(data) == "null" {
		return nil
	}
	var split httpapi.OrderTenderSplit
	decoder := json.NewDecoder(bytes.NewReader(data))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&split) != nil || decoder.Decode(new(any)) != io.EOF ||
		!split.State.Valid() || split.Currency != order.Currency || split.WalletMinor < 1 ||
		split.CashMinor < 1 || split.WalletMinor >= order.TotalMinor ||
		split.CashMinor != order.TotalMinor-split.WalletMinor ||
		order.HandoverMethod == nil || *order.HandoverMethod != httpapi.HandoverMethodDelivery ||
		order.DeliverySource == nil || *order.DeliverySource != httpapi.DeliverySourceBthwani {
		return errors.New("invalid mixed payment evidence")
	}
	order.PaymentSplit = &split
	return nil
}
