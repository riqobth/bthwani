import {
  ServiceError,
  type Session,
  type StoreSubmission,
  productClient,
} from "@bthwani/api-client";
import { useCallback, useEffect, useMemo, useState } from "react";
type AuthState =
  "checking" | "unauthenticated" | "forbidden" | "ready" | "error";
const BROWSER_SESSION: Session = { mode: "browser" };
export function useOperatorSession() {
  const client = useMemo(
    () =>
      productClient(window.location.origin, window.location.origin, "browser"),
    [],
  );
  const [authState, setAuthState] = useState<AuthState>("checking");
  const [submissions, setSubmissions] = useState<StoreSubmission[]>([]);
  const [loadingQueue, setLoadingQueue] = useState(false);
  const [bannerError, setBannerError] = useState<string | null>(null);
  const [loggingOut, setLoggingOut] = useState(false);

  const loadQueue = useCallback(async () => {
    setLoadingQueue(true);
    setBannerError(null);
    try {
      const rows = await client.storeSubmissions(BROWSER_SESSION);
      setSubmissions(rows);
      setAuthState("ready");
    } catch (err) {
      if (err instanceof ServiceError) {
        if (err.status === 401) {
          setSubmissions([]);
          setAuthState("unauthenticated");
          return;
        }
        if (err.status === 403) {
          setSubmissions([]);
          setAuthState("forbidden");
          return;
        }
      }
      setAuthState((prev) => (prev === "ready" ? "ready" : "error"));
      setBannerError("تعذر تحميل قائمة المراجعة من الخادم.");
    } finally {
      setLoadingQueue(false);
    }
  }, [client]);

  useEffect(() => {
    void loadQueue();
  }, [loadQueue]);

  async function handleLogout() {
    if (loggingOut) return;
    setLoggingOut(true);
    setBannerError(null);
    try {
      await client.logout(BROWSER_SESSION);
      setSubmissions([]);
      setAuthState("unauthenticated");
    } catch {
      setBannerError("تعذر إنهاء الجلسة حاليًا.");
    } finally {
      setLoggingOut(false);
    }
  }

  function onUnauthorized() {
    setSubmissions([]);
    setAuthState("unauthenticated");
  }
  function onForbidden() {
    setSubmissions([]);
    setAuthState("forbidden");
  }
  return {
    client,
    authState,
    submissions,
    loadingQueue,
    bannerError,
    loggingOut,
    loadQueue,
    handleLogout,
    onUnauthorized,
    onForbidden,
  };
}
