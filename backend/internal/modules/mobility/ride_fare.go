package mobility

import (
	"encoding/json"
	"net/http"

	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
)

func writeRideResult(w http.ResponseWriter, raw []byte, err error, id int64) {
	if err != nil {
		switch httpapi.PGCode(err) {
		case "40001":
			httpapi.WriteError(w, 409)
		case "22023":
			httpapi.WriteError(w, 400)
		default:
			httpapi.WriteError(w, 503)
		}
		return
	}
	if len(raw) == 0 || string(raw) == "null" {
		httpapi.WriteError(w, 404)
		return
	}
	var out httpapi.Ride
	if json.Unmarshal(raw, &out) != nil || out.Id != id {
		httpapi.WriteError(w, 503)
		return
	}
	httpapi.WriteJSON(w, 200, out)
}
