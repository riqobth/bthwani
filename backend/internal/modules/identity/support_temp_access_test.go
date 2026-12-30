package identity

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/google/uuid"
)

type fakeSupportTempStore struct {
	grantFn  func(context.Context, uuid.UUID, uuid.UUID, int64, int64, string, int64, int32, string) ([]byte, error)
	revokeFn func(context.Context, uuid.UUID, int64, int64, uuid.UUID, string) ([]byte, error)
	verifyFn func(context.Context, uuid.UUID, string, int64) ([]byte, error)
	listFn   func(context.Context, uuid.UUID) ([]byte, error)
}

func (f fakeSupportTempStore) Grant(ctx context.Context, s, r uuid.UUID, sp, tp int64, sk string, sid int64, ttl int32, reason string) ([]byte, error) {
	return f.grantFn(ctx, s, r, sp, tp, sk, sid, ttl, reason)
}
func (f fakeSupportTempStore) Revoke(ctx context.Context, s uuid.UUID, gid, rev int64, r uuid.UUID, reason string) ([]byte, error) {
	return f.revokeFn(ctx, s, gid, rev, r, reason)
}
func (f fakeSupportTempStore) Verify(ctx context.Context, s uuid.UUID, sk string, sid int64) ([]byte, error) {
	return f.verifyFn(ctx, s, sk, sid)
}
func (f fakeSupportTempStore) List(ctx context.Context, s uuid.UUID) ([]byte, error) {
	return f.listFn(ctx, s)
}

func TestSupportTempAccessHandlers(t *testing.T) {
	actor := uuid.New()
	reqID := "11111111-1111-4111-8111-111111111111"
	var grantedTTL int32
	store := fakeSupportTempStore{
		grantFn: func(_ context.Context, _ uuid.UUID, r uuid.UUID, sp, tp int64, sk string, sid int64, ttl int32, reason string) ([]byte, error) {
			grantedTTL = ttl
			return json.Marshal(map[string]any{
				"id": 1, "requestId": r.String(), "supportPersonId": sp, "targetPersonId": tp,
				"scopeKind": sk, "scopeId": sid, "readOnly": true, "reason": reason, "state": "active", "revision": 1,
			})
		},
		revokeFn: func(_ context.Context, _ uuid.UUID, gid, rev int64, _ uuid.UUID, _ string) ([]byte, error) {
			if rev != 1 {
				return []byte("409"), nil
			}
			return json.Marshal(map[string]any{"id": gid, "state": "revoked", "revision": 2, "readOnly": true})
		},
		verifyFn: func(_ context.Context, _ uuid.UUID, sk string, sid int64) ([]byte, error) {
			if sk == "order" && sid == 7 {
				return json.Marshal(map[string]any{"id": 1, "readOnly": true, "state": "active"})
			}
			return []byte("403"), nil
		},
		listFn: func(_ context.Context, _ uuid.UUID) ([]byte, error) {
			return []byte(`[{"id":1,"readOnly":true,"state":"active"}]`), nil
		},
	}

	mux := http.NewServeMux()
	h := NewSupportTempAccessHandler(store, func(http.ResponseWriter, *http.Request) (uuid.UUID, bool) { return actor, true })
	h.RegisterRoutes(mux)

	t.Run("grant read-only access", func(t *testing.T) {
		body, _ := json.Marshal(map[string]any{
			"requestId": reqID, "supportPersonId": 10, "targetPersonId": 20,
			"scopeKind": "order", "scopeId": 7, "ttlSeconds": 1800, "reason": "مراجعة بلاغ العميل",
		})
		req := httptest.NewRequest(http.MethodPost, "/identity/support-access", bytes.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != http.StatusCreated || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatalf("got %d (%s)", w.Code, w.Body.String())
		}
	})

	for _, test := range []struct {
		name    string
		ttl     int32
		status  int
		wantTTL int32
	}{
		{"accept minimum TTL", 60, http.StatusCreated, 60},
		{"accept maximum TTL", 14400, http.StatusCreated, 14400},
		{"reject below minimum TTL", 59, http.StatusBadRequest, 0},
		{"reject above maximum TTL", 14401, http.StatusBadRequest, 0},
	} {
		t.Run(test.name, func(t *testing.T) {
			grantedTTL = 0
			body, _ := json.Marshal(map[string]any{
				"requestId": reqID, "supportPersonId": 10, "targetPersonId": 20,
				"scopeKind": "order", "scopeId": 7, "ttlSeconds": test.ttl, "reason": "اختبار",
			})
			req := httptest.NewRequest(http.MethodPost, "/identity/support-access", bytes.NewReader(body))
			req.Header.Set("Content-Type", "application/json")
			w := httptest.NewRecorder()
			mux.ServeHTTP(w, req)
			if w.Code != test.status || grantedTTL != test.wantTTL {
				t.Fatalf("TTL %d returned status %d and passed %d to the store, want %d and %d", test.ttl, w.Code, grantedTTL, test.status, test.wantTTL)
			}
		})
	}

	t.Run("reject invalid scope kind", func(t *testing.T) {
		req := httptest.NewRequest(http.MethodGet, "/identity/support-access/verify?scopeKind=admin&scopeId=7", nil)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != http.StatusBadRequest {
			t.Fatalf("expected 400, got %d", w.Code)
		}
	})

	t.Run("verify active vs denied", func(t *testing.T) {
		req := httptest.NewRequest(http.MethodGet, "/identity/support-access/verify?scopeKind=order&scopeId=7", nil)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != http.StatusOK {
			t.Fatalf("expected 200, got %d", w.Code)
		}
		req = httptest.NewRequest(http.MethodGet, "/identity/support-access/verify?scopeKind=order&scopeId=99", nil)
		w = httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != http.StatusForbidden {
			t.Fatalf("expected 403, got %d", w.Code)
		}
	})

	t.Run("revoke and stale conflict", func(t *testing.T) {
		body, _ := json.Marshal(map[string]any{"requestId": reqID, "expectedRevision": 1, "reason": "انتهت المراجعة"})
		req := httptest.NewRequest(http.MethodPost, "/identity/support-access/1/revoke", bytes.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != http.StatusOK {
			t.Fatalf("expected 200, got %d", w.Code)
		}
		body, _ = json.Marshal(map[string]any{"requestId": reqID, "expectedRevision": 2, "reason": "تكرار قديم"})
		req = httptest.NewRequest(http.MethodPost, "/identity/support-access/1/revoke", bytes.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		w = httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != http.StatusConflict {
			t.Fatalf("expected 409, got %d", w.Code)
		}
	})
}
