import {
  ServiceError,
  type Session,
  type StoreSubmission,
  productClient,
} from "@bthwani/api-client";
import { operatorDevelopmentCredentials } from "@bthwani/ui/shared/dev-session-config";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
type AuthState =
  "checking" | "unauthenticated" | "forbidden" | "ready" | "error";
export function useOperatorSession() {
  const session = useRef<Session>({ mode: "browser" });
  const client = useMemo(
    () =>
      productClient(window.location.origin, window.location.origin, "browser"),
    [],
  );
  const [authState, setAuthState] = useState<AuthState>("checking");
  const [submissions, setSubmissions] = useState<StoreSubmission[]>([]);
  const [openSupportCount, setOpenSupportCount] = useState(0);
  const [openSupportMore, setOpenSupportMore] = useState(false);
  const [supportCountReady,setSupportCountReady]=useState(false);
  const [loadingQueue, setLoadingQueue] = useState(false);
  const [queueReadState,setQueueReadState]=useState<'loading'|'ready'|'denied'|'error'>('loading');
  const [bannerError, setBannerError] = useState<string | null>(null);
  const [loggingOut, setLoggingOut] = useState(false);
  const [developerLoginPending,setDeveloperLoginPending]=useState(false);
  const developerLoginAttempted=useRef(false);
  const developerCredentials=useMemo(()=>operatorDevelopmentCredentials(import.meta.env.DEV,window.location.origin,
    import.meta.env.VITE_BTHWANI_DEV_LOGIN_ROLE,import.meta.env.VITE_BTHWANI_DEV_LOGIN_EMAIL,
    import.meta.env.VITE_BTHWANI_DEV_LOGIN_PASSWORD),[]);
  // Only the current read may publish account state. Logout and access
  // invalidation retire all outstanding authorized responses immediately.
  const readGeneration = useRef(0);
  const logoutPending = useRef(false);

  const loadQueue = useCallback(async () => {
    if (logoutPending.current) return;
    const generation = ++readGeneration.current;
    const current = () => readGeneration.current === generation && !logoutPending.current;
    setLoadingQueue(true);
    setQueueReadState('loading');
    setSupportCountReady(false);
    setBannerError(null);
    try {
      await client.me(session.current);
      if (!current()) return;
      const rows = await client.storeSubmissions(session.current);
      if (!current()) return;
      setSubmissions(rows);
      setQueueReadState('ready');
      setAuthState("ready");
      try {
        const cases = await client.supportCases(
          session.current,
          true,
          undefined,
          "open",
        );
        if (!current()) return;
        setOpenSupportCount(cases.items.length);
        setOpenSupportMore(Boolean(cases.more));
        setSupportCountReady(true);
      } catch {
        if(current()){
          setOpenSupportCount(0);
          setOpenSupportMore(false);
          setSupportCountReady(false);
        }
      }
    } catch (err) {
      if (!current()) return;
      if (err instanceof ServiceError) {
        if (err.status === 401) {
          session.current = { mode: "browser" };
          setQueueReadState('denied');
          setSubmissions([]);
          setOpenSupportCount(0);
          setOpenSupportMore(false);
          setSupportCountReady(false);
          setAuthState("unauthenticated");
          return;
        }
        if (err.status === 403 || err.status === 404) {
          setQueueReadState('denied');
          setSubmissions([]);
          setOpenSupportCount(0);
          setOpenSupportMore(false);
          setSupportCountReady(false);
          setAuthState("forbidden");
          return;
        }
      }
      setAuthState((prev) => (prev === "ready" ? "ready" : "error"));
      setSubmissions([]);
      setQueueReadState('error');
      setBannerError("تعذر تحميل قائمة المراجعة من الخادم.");
    } finally {
      if (current()) setLoadingQueue(false);
    }
  }, [client]);

  useEffect(() => {
    void loadQueue();
  }, [loadQueue]);

  useEffect(()=>{
    if(authState!=="unauthenticated"||!developerCredentials||developerLoginAttempted.current)return;
    developerLoginAttempted.current=true;
    setDeveloperLoginPending(true);
    void client.login(developerCredentials.identifier,developerCredentials.password).then(async signedIn=>{
      session.current=signedIn;
      await loadQueue();
    }).catch(()=>{
      setAuthState("unauthenticated");
    }).finally(()=>{
      setDeveloperLoginPending(false);
    });
  },[authState,client,developerCredentials,loadQueue]);

  async function handleLogout() {
    if (logoutPending.current) return;
    developerLoginAttempted.current=true;
    logoutPending.current = true;
    readGeneration.current++;
    setLoadingQueue(false);
    setLoggingOut(true);
    setBannerError(null);
    try {
      await client.logout(session.current);
      session.current = { mode: "browser" };
      setSubmissions([]);
      setOpenSupportCount(0);
      setOpenSupportMore(false);
      setSupportCountReady(false);
      setAuthState("unauthenticated");
    } catch {
      setBannerError("تعذر إنهاء الجلسة حاليًا.");
    } finally {
      logoutPending.current = false;
      setLoggingOut(false);
    }
  }

  const onUnauthorized=useCallback(()=>{
    readGeneration.current++;
    session.current={mode:'browser'};
    setLoadingQueue(false);
    setQueueReadState('denied');
    setSubmissions([]);
    setOpenSupportCount(0);
    setOpenSupportMore(false);
    setSupportCountReady(false);
    setAuthState("unauthenticated");
  },[]);
  const onForbidden=useCallback(()=>{
    readGeneration.current++;
    setLoadingQueue(false);
    setQueueReadState('denied');
    setSubmissions([]);
    setOpenSupportCount(0);
    setOpenSupportMore(false);
    setSupportCountReady(false);
    setAuthState("forbidden");
  },[]);
  return {
    client,
    session: session.current,
    authState,
    submissions,
    openSupportCount,
    openSupportMore,
    supportCountReady,
    loadingQueue,
    queueReadState,
    bannerError,
    loggingOut,
    developerLoginPending,
    loadQueue,
    handleLogout,
    onUnauthorized,
    onForbidden,
  };
}
