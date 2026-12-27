// Package browser owns the origin checks for requests using ambient browser credentials.
package browser

import "net/http"

// Origins contains the explicitly trusted browser origins for the local server.
// Without an explicit list, only the server's own origin is accepted.
type Origins struct {
	Local   string
	Allowed []string
}

func (o Origins) Allows(origin string) bool {
	if len(o.Allowed) == 0 {
		return origin == o.Local
	}
	for _, allowed := range o.Allowed {
		if origin == allowed {
			return true
		}
	}
	return false
}

// RequestAllowed requires a single, trusted Origin header.
func (o Origins) RequestAllowed(r *http.Request) bool {
	values := r.Header.Values("Origin")
	return len(values) == 1 && o.Allows(values[0])
}

// WriteAllowed permits non-browser requests without ambient cookies or Origin.
func (o Origins) WriteAllowed(r *http.Request) bool {
	switch r.Method {
	case http.MethodPost, http.MethodPut, http.MethodPatch, http.MethodDelete:
	default:
		return true
	}
	if len(r.Cookies()) == 0 && len(r.Header.Values("Origin")) == 0 {
		return true
	}
	return o.RequestAllowed(r)
}
