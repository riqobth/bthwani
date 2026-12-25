package commerce

import (
	"encoding/json"
	"net/http"
	"sort"
	"time"

	"github.com/jackc/pgx/v5/pgtype"
	"github.com/riqobth/bthwani/backend/internal/modules/catalog"
	commercequeries "github.com/riqobth/bthwani/backend/internal/modules/commerce/internal/queries"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

type currentStockOffer struct {
	ID        int64  `json:"id"`
	Title     string `json:"title"`
	Unit      string `json:"unit"`
	StockQty  int32  `json:"stockQty"`
	Available bool   `json:"available"`
}

// stockPriorities joins historical demand to the current, authorized offer.
// Measured quantities and changed descriptions cannot be compared to discrete
// stock. Absence from the top five does not establish zero demand.
func stockPriorities(raw []byte, storeID int64, days int) (httpapi.StoreStockPriorities, bool, bool) {
	var snapshot struct {
		Performance *httpapi.StorePerformance `json:"performance"`
		Stock       []currentStockOffer       `json:"stock"`
	}
	out := httpapi.StoreStockPriorities{Priorities: []httpapi.StoreStockPriority{}}
	if json.Unmarshal(raw, &snapshot) != nil {
		return out, false, false
	}
	if snapshot.Performance == nil {
		return out, true, true
	}
	performance := *snapshot.Performance
	if performance.StoreId != storeID || int(performance.Days) != days ||
		performance.Until.Sub(performance.From) != time.Duration(days)*24*time.Hour ||
		len(performance.TopItems) > 5 || snapshot.Stock == nil {
		return out, false, false
	}
	stock := make(map[int64]currentStockOffer, len(snapshot.Stock))
	for _, item := range snapshot.Stock {
		if !httpapi.ValidSafeID(item.ID) || item.StockQty < 0 || item.Title == "" || item.Unit == "" {
			return out, false, false
		}
		if _, exists := stock[item.ID]; exists {
			return out, false, false
		}
		stock[item.ID] = item
	}
	for _, historical := range performance.TopItems {
		item, exists := stock[historical.ItemId]
		if !exists || historical.MeasurementKind != nil || item.Title != historical.Title ||
			item.Unit != historical.Unit || !httpapi.ValidSafeID(historical.OrderCount) {
			continue
		}
		attention := catalog.StockAttention(item.Available, item.StockQty)
		if attention == nil {
			continue
		}
		out.Priorities = append(out.Priorities, httpapi.StoreStockPriority{
			ItemId: item.ID, Title: item.Title, Unit: item.Unit, StockQty: int64(item.StockQty),
			OrderCount: historical.OrderCount, Attention: httpapi.StoreStockPriorityAttention(*attention),
		})
	}
	sort.Slice(out.Priorities, func(i, j int) bool {
		a, b := out.Priorities[i], out.Priorities[j]
		if a.Attention != b.Attention {
			return a.Attention == httpapi.StoreStockPriorityAttentionEmpty
		}
		if a.OrderCount != b.OrderCount {
			return a.OrderCount > b.OrderCount
		}
		if a.StockQty != b.StockQty {
			return a.StockQty < b.StockQty
		}
		return a.ItemId < b.ItemId
	})
	out.Performance = performance
	return out, true, false
}

func (a Commerce) GetStoreStockPriorities(w http.ResponseWriter, r *http.Request, id int64, params httpapi.GetStoreStockPrioritiesParams) {
	subject, ok := a.requireLinkedSubject(w, r)
	if !ok {
		return
	}
	if !httpapi.ValidSafeID(id) || (params.Days != 7 && params.Days != 30) {
		httpapi.WriteError(w, 400)
		return
	}
	raw, err := a.queries.StoreStockPriorities(r.Context(), commercequeries.StoreStockPrioritiesParams{
		Subject: pgtype.UUID{Bytes: subject, Valid: true}, StoreID: id, WindowDays: int32(params.Days),
	})
	if err != nil {
		httpapi.WriteError(w, 503)
		return
	}
	result, valid, missing := stockPriorities(raw, id, int(params.Days))
	if !valid {
		httpapi.WriteError(w, 503)
		return
	}
	if missing {
		httpapi.WriteError(w, 404)
		return
	}
	httpapi.WriteJSON(w, 200, result)
}
