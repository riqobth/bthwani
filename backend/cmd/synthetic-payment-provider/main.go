// synthetic-payment-provider serves isolated, authenticated qualification fixtures.
// It is never a payment processor. Fixtures persist in isolated state files.
package main

import (
	"crypto/sha256"
	"crypto/subtle"
	"encoding/json"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"regexp"
	"strconv"
	"sync"
	"time"
)

type transfer struct {
	Provider        string `json:"provider"`
	Reference       string `json:"reference"`
	WalletReference string `json:"walletReference"`
	Status          string `json:"status"`
	Currency        string `json:"currency"`
	GrossMinor      int64  `json:"grossMinor"`
	FeeMinor        int64  `json:"feeMinor"`
	NetMinor        int64  `json:"netMinor"`
}

var uuidPattern = regexp.MustCompile(`^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`)
var currencyPattern = regexp.MustCompile(`^[A-Z]{3}$`)

func validID(s string) bool {
	return uuidPattern.MatchString(s) && s != "00000000-0000-0000-0000-000000000000"
}
func validProvider(s string) bool { return s == "synthetic-a" || s == "synthetic-b" }
func (t transfer) valid() bool {
	return validProvider(t.Provider) && validID(t.Reference) && validID(t.WalletReference) &&
		(t.Status == "pending" || t.Status == "failed" || t.Status == "confirmed") && currencyPattern.MatchString(t.Currency) &&
		t.GrossMinor > 0 && t.GrossMinor <= 9007199254740991 && t.FeeMinor >= 0 && t.FeeMinor < t.GrossMinor && t.NetMinor == t.GrossMinor-t.FeeMinor
}
func authorized(r *http.Request, token string) bool {
	if token == "" {
		return false
	}
	actual := sha256.Sum256([]byte(r.Header.Get("Authorization")))
	expected := sha256.Sum256([]byte("Bearer " + token))
	return subtle.ConstantTimeCompare(actual[:], expected[:]) == 1
}

type simulator struct {
	readToken, adminToken   string
	payoutToken, payoutPath string
	evidencePath            string
	payouts                 map[string]payout
	mu                      sync.Mutex
	transfers               map[string]transfer
	ownership               map[string]ownershipProof
	readFaults              map[string]readFault
}

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}
func (s *simulator) seed(w http.ResponseWriter, r *http.Request) {
	if !authorized(r, s.adminToken) {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, 4096)
	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()
	var t transfer
	if dec.Decode(&t) != nil || dec.Decode(new(any)) != io.EOF || !t.valid() {
		http.Error(w, "invalid transfer", http.StatusBadRequest)
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	key := t.Provider + "/" + t.Reference
	if old, ok := s.transfers[key]; ok {
		if old == t {
			writeJSON(w, http.StatusOK, old)
			return
		}
		previousStatus := old.Status
		old.Status = t.Status
		if previousStatus != "pending" || t.Status == "pending" || old != t {
			http.Error(w, "conflicting transfer", http.StatusConflict)
			return
		}
	} else if len(s.transfers) >= 10000 {
		http.Error(w, "capacity", http.StatusServiceUnavailable)
		return
	}
	next := make(map[string]transfer, len(s.transfers)+1)
	for k, v := range s.transfers {
		next[k] = v
	}
	next[key] = t
	published, err := writeState(s.evidencePath, evidenceState{Transfers: next, Ownership: s.ownership})
	if published {
		s.transfers = next
	}
	if err != nil {
		http.Error(w, "evidence state unavailable", http.StatusServiceUnavailable)
		return
	}
	writeJSON(w, http.StatusOK, t)
}
func (s *simulator) read(w http.ResponseWriter, r *http.Request) {
	if !authorized(r, s.readToken) {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	provider, reference := r.PathValue("provider"), r.PathValue("reference")
	if r.Pattern == "GET /v2/transactions/{reference}" {
		provider = "synthetic-b"
	} else if provider != "synthetic-a" {
		http.NotFound(w, r)
		return
	}
	if !validProvider(provider) || !validID(reference) {
		http.NotFound(w, r)
		return
	}
	s.mu.Lock()
	t, ok := s.transfers[provider+"/"+reference]
	fault, faulty := s.readFaults[provider+"/"+reference]
	if ok && faulty {
		delete(s.readFaults, provider+"/"+reference)
	}
	s.mu.Unlock()
	if !ok {
		http.NotFound(w, r)
		return
	}
	if faulty {
		if fault.DelayMillis > 0 {
			timer := time.NewTimer(time.Duration(fault.DelayMillis) * time.Millisecond)
			defer timer.Stop()
			select {
			case <-r.Context().Done():
				return
			case <-timer.C:
			}
		}
		if fault.Unavailable {
			http.Error(w, "synthetic unavailable", http.StatusServiceUnavailable)
			return
		}
	}
	if provider == "synthetic-b" {
		states := map[string]string{"pending": "waiting", "confirmed": "settled", "failed": "declined"}
		writeJSON(w, http.StatusOK, map[string]any{
			"transactionId": t.Reference, "walletId": t.WalletReference, "state": states[t.Status],
			"amount": map[string]any{"currency": t.Currency, "gross": t.GrossMinor, "fee": t.FeeMinor, "net": t.NetMinor},
		})
		return
	}
	writeJSON(w, http.StatusOK, t)
}
func (s *simulator) handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(http.StatusOK) })
	mux.HandleFunc("POST /admin/transfers", s.seed)
	mux.HandleFunc("POST /admin/read-faults", s.setReadFault)
	mux.HandleFunc("GET /transfers/{provider}/{reference}", s.read)
	mux.HandleFunc("GET /v2/transactions/{reference}", s.read)
	mux.HandleFunc("POST /admin/ownership", s.seedOwnership)
	mux.HandleFunc("GET /ownership/{requestId}", s.readOwnership)
	mux.HandleFunc("PUT /payouts/{reference}", s.payoutRequest)
	mux.HandleFunc("GET /payouts/{reference}", s.payoutRequest)
	mux.HandleFunc("POST /admin/payouts", s.payoutRequest)
	return mux
}
func main() {
	read, admin := os.Getenv("SYNTHETIC_READ_TOKEN"), os.Getenv("SYNTHETIC_ADMIN_TOKEN")
	payoutToken, payoutPath := os.Getenv("SYNTHETIC_PAYOUT_TOKEN"), os.Getenv("SYNTHETIC_PAYOUT_STATE")
	if read == "" || admin == "" || payoutToken == "" || read == admin || payoutToken == read || payoutToken == admin {
		log.Fatal("distinct synthetic provider tokens required")
	}
	lock, err := lockPayoutState(payoutPath)
	if err != nil {
		log.Fatal("synthetic payout state lock unavailable")
	}
	defer lock.Close()
	payouts, err := loadPayoutState(payoutPath)
	if err != nil {
		log.Fatal("invalid synthetic payout state")
	}
	evidencePath := payoutPath + ".evidence"
	evidence, err := loadEvidenceState(evidencePath)
	if err != nil {
		log.Fatal("invalid synthetic evidence state")
	}
	address := os.Getenv("SYNTHETIC_LISTEN")
	host, port, err := net.SplitHostPort(address)
	number, parseErr := strconv.Atoi(port)
	if err != nil || host != "127.0.0.1" || parseErr != nil || number < 1 || number > 65535 {
		log.Fatal("explicit loopback listener required")
	}
	server := http.Server{Addr: address, Handler: (&simulator{readToken: read, adminToken: admin, payoutToken: payoutToken, payoutPath: payoutPath, payouts: payouts,
		evidencePath: evidencePath, transfers: evidence.Transfers, ownership: evidence.Ownership}).handler(),
		ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 10 * time.Second, WriteTimeout: 10 * time.Second, IdleTimeout: 30 * time.Second}
	log.Fatal(server.ListenAndServe())
}
