package main

import "net/http"

// Cookie-authenticated mutations require an allowed browser origin on every
// product route. Native token requests have no ambient cookie or origin.
func browserWriteAllowed(r *http.Request, local string, origins []string) bool {
	switch r.Method {
	case http.MethodPost, http.MethodPut, http.MethodPatch, http.MethodDelete:
	default:
		return true
	}
	values := r.Header.Values("Origin")
	if len(r.Cookies()) == 0 && len(values) == 0 {
		return true
	}
	return len(values) == 1 && browserOriginAllowed(values[0], local, origins)
}
