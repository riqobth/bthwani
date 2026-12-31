package notifications

import (
 "encoding/json"
 "net/http"

 "github.com/riqobth/bthwani/backend/internal/modules/notifications/internal/queries"
 "github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func (a *Notifications) GetMerchantReservationAttention(w http.ResponseWriter, r *http.Request, store int64) {
 subject, ok := a.requireLinkedSubject(w,r)
 if !ok { return }
 if !httpapi.ValidSafeID(store) { httpapi.WriteError(w,400); return }
 raw,err := a.queries.ReservationAttention(r.Context(),queries.ReservationAttentionParams{
  Subject:basketSubject(subject),StoreID:store,
 })
 writeNotificationResult(w,raw,err,func(raw []byte) bool {
  var value struct { PendingCount *int64 `json:"pendingCount"` }
  return json.Unmarshal(raw,&value)==nil && value.PendingCount!=nil && *value.PendingCount>=0
 })
}
