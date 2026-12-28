package httpapi

import "testing"

// Registering every route catches ambiguous Go ServeMux patterns at startup.
func TestRoutesRegister(t *testing.T) {
	Handler(nil)
}
