// Package bootstrap composes and runs the local synthetic API.
package bootstrap

import (
	"context"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"os"
	"strings"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/riqobth/bthwani/backend/internal/modules/finance"
	"github.com/riqobth/bthwani/backend/internal/platform/observability"
	"github.com/riqobth/bthwani/backend/internal/transport/browser"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"github.com/riqobth/bthwani/backend/internal/web"
)

// Run starts the explicitly local server and drains requests when stop is cancelled.
// Startup has its own deadline and does not limit the server lifetime.
func Run(stop context.Context, getenv func(string) string, output io.Writer) error {
	config, err := loadLocalConfig(getenv)
	if err != nil {
		return err
	}
	diagnostics, err := observability.New()
	if err != nil {
		slog.Warn("platform diagnostics unavailable")
	} else {
		config.db.ConnConfig.Tracer = diagnostics
		defer func() {
			ctx, cancel := context.WithTimeout(context.Background(), time.Second)
			defer cancel()
			_ = diagnostics.Shutdown(ctx)
		}()
	}
	startup, cancel := context.WithTimeout(stop, 10*time.Second)
	defer cancel()
	db, err := pgxpool.NewWithConfig(startup, config.db)
	if err != nil {
		return errors.New("database configuration failed")
	}
	defer db.Close()
	if db.Ping(startup) != nil {
		return errors.New("database connection failed")
	}
	var history *observability.History
	if diagnostics != nil {
		var postgres *pgxpool.Pool
		if config.diagnosticsDB != nil {
			postgres, err = pgxpool.NewWithConfig(stop, config.diagnosticsDB)
			if err != nil {
				slog.Warn("postgres diagnostics connection unavailable")
			} else {
				defer postgres.Close()
			}
		}
		if err := diagnostics.ObservePool(db); err != nil {
			slog.Warn("database pool diagnostics unavailable")
		}
		historyCtx, stopHistory := context.WithCancel(stop)
		history = observability.StartHistory(historyCtx, diagnostics, postgres)
		defer func() {
			stopHistory()
			history.Wait()
		}()
	}

	// Local identity and payment services never inherit an external proxy.
	transport := http.DefaultTransport.(*http.Transport).Clone()
	transport.Proxy = nil
	defer transport.CloseIdleConnections()
	client := &http.Client{Transport: transport, Timeout: 2 * time.Second,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	a := newAPI(db, config.identity.String(), client)
	a.Observability = observability.NewHandler(history, a.Identity.RequireSubject, a.Identity.AuthorizePlatformObservability)
	if config.developerWebhookKey != nil {
		a.Developer.ConfigureWebhookSigning(config.developerWebhookKey, true)
	}
	alertsCtx, stopAlerts := context.WithCancel(stop)
	alertsDone := make(chan struct{})
	marketingDone := make(chan struct{})
	orderAttentionDone := make(chan struct{})
	providerReconciliationDone := make(chan struct{})
	webhookDeliveryDone := make(chan struct{})
	go func() {
		defer close(providerReconciliationDone)
		finance.RunDailyProviderReconciliation(observability.WithJob(alertsCtx, observability.ProviderReconciliation, diagnostics), db)
	}()
	go func() {
		defer close(orderAttentionDone)
		runOrderAttentionReconciliation(observability.WithJob(alertsCtx, observability.OrderAttention, diagnostics), db)
	}()
	go func() {
		defer close(alertsDone)
		a.Notifications.RunOfferAlertReconciliation(observability.WithJob(alertsCtx, observability.OfferAlerts, diagnostics))
	}()
	go func() {
		defer close(marketingDone)
		a.Notifications.RunStoreOfferMarketing(observability.WithJob(alertsCtx, observability.StoreMarketing, diagnostics))
	}()
	go func() {
		defer close(webhookDeliveryDone)
		a.Developer.RunDeliveryRunner(observability.WithJob(alertsCtx, observability.WebhookDelivery, diagnostics), 2*time.Second)
	}()
	defer func() {
		stopAlerts()
		<-alertsDone
		<-marketingDone
		<-orderAttentionDone
		<-providerReconciliationDone
		<-webhookDeliveryDone
	}()
	if config.paymentProvider != nil {
		a.Finance.ConfigureSyntheticPaymentProvider(config.paymentProvider.String(), config.paymentToken, client)
		a.Finance.ConfigureSyntheticPayoutToken(config.payoutToken)
	}
	product := httpapi.HandlerWithOptions(a, httpapi.StdHTTPServerOptions{
		ErrorHandlerFunc: func(w http.ResponseWriter, _ *http.Request, _ error) { httpapi.WriteError(w, 400) },
	})

	listener, err := net.Listen("tcp4", config.listen)
	if err != nil {
		return errors.New("API listener failed")
	}
	defer listener.Close()
	local := "http://" + listener.Addr().String()
	origins := browser.Origins{Local: local, Allowed: config.browserOrigins}
	mux := http.NewServeMux()
	if err := a.Identity.RegisterBrowserRoutes(mux, product, origins); err != nil {
		return err
	}
	a.Developer.RegisterRoutes(mux)
	// OpenAPI owns product routing. More specific browser and web routes take
	// precedence, and unknown product paths are rejected by the generated mux.
	mux.Handle("/", product)

	webRoot, origin := getenv("BTHWANI_API_WEB_ROOT"), getenv("BTHWANI_API_CUSTOMER_WEB_ORIGIN")
	if origin != "" && webRoot == "" {
		return errors.New("Customer Web origin requires a web export root")
	}
	if webRoot != "" {
		root, err := os.OpenRoot(webRoot)
		if err != nil {
			return errors.New("invalid web export root")
		}
		defer root.Close()
		if err := web.RegisterCustomer(mux, root.FS(), origin, a.Merchants.ReadPublicStorePage); err != nil {
			return fmt.Errorf("invalid Customer Web export: %w", err)
		}
	}

	var productHandler http.Handler = mux
	if diagnostics != nil {
		productHandler = diagnostics.WrapHTTP(mux)
	}
	srv := &http.Server{
		Handler:           newRequestHandler(productHandler, listener.Addr().String(), origins),
		ReadHeaderTimeout: 3 * time.Second, ReadTimeout: 6 * time.Second,
		WriteTimeout: 8 * time.Second, IdleTimeout: 30 * time.Second, MaxHeaderBytes: 32768,
	}
	if _, err := fmt.Fprintln(output, local); err != nil {
		return fmt.Errorf("report API address: %w", err)
	}
	return serveUntilStopped(srv, listener, stop, 4*time.Second)
}

func newRequestHandler(next http.Handler, host string, origins browser.Origins) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Host != host || !origins.WriteAllowed(r) {
			httpapi.WriteError(w, 403)
			return
		}
		timeout := 6 * time.Second
		if conversationSend(r) {
			// Video processing has its own bounded 15-second deadline.
			timeout = 20 * time.Second
			_ = http.NewResponseController(w).SetWriteDeadline(time.Now().Add(22 * time.Second))
		}
		ctx, cancel := context.WithTimeout(r.Context(), timeout)
		defer cancel()
		next.ServeHTTP(w, r.WithContext(ctx))
	})
}

func conversationSend(r *http.Request) bool {
	if r.Method != http.MethodPost {
		return false
	}
	parts := strings.Split(strings.Trim(r.URL.Path, "/"), "/")
	switch {
	case len(parts) == 3 && parts[0] == "stores" && parts[2] == "my-inquiry":
		return true
	case len(parts) == 4 && parts[0] == "stores" && parts[2] == "inquiries":
		return true
	case len(parts) == 4 && parts[0] == "orders" && parts[2] == "conversation" && parts[3] == "messages":
		return true
	case len(parts) == 5 && parts[0] == "stores" && parts[2] == "orders" && parts[4] == "messages":
		return true
	default:
		return false
	}
}
