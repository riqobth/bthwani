package main

import "net/http"

// Register only product prefixes. Identity and browser proxy routes have their
// own handlers and security boundaries in main.
func registerProductRoutes(mux *http.ServeMux, product http.Handler) {
	for _, prefix := range []string{
		"/appearance/", "/store-media/", "/stores", "/stores/", "/orders", "/orders/", "/delivery-locations/", "/delivery-arrivals/",
		"/content/", "/category-icons/", "/logistics/", "/mobility/", "/shopping/", "/wallet", "/captain/", "/merchant/", "/customer/", "/operator/",
		"/catalogue/categories", "/discovery-categories",
	} {
		mux.Handle(prefix, product)
	}
}
