import createClient from "openapi-fetch";
import type {Session} from './domains/identity/contracts';
import type {Store} from './domains/merchants/contracts';
import type { paths } from "./generated/api.generated";
import { ServiceError } from "./service-error";
import { nativeSessionFromToken } from "./domains/identity/identity-validation";
import {
record,
serviceOrigin,
storeId,
validToken,
} from "./validation/primitives";
import { parseStore,parseStores } from "./domains/merchants/stores-validation";
export function createClientContext(
  apiUrl: string,
  identityUrl: string,
  mode: Session["mode"],
) {
  apiUrl = serviceOrigin(apiUrl);
  identityUrl = serviceOrigin(identityUrl);
  if (
    mode === "browser" &&
    (apiUrl !== identityUrl ||
      (typeof window !== "undefined" && window.location.origin !== apiUrl))
  )
    throw new ServiceError(400);
  const credentials: RequestCredentials =
    mode === "browser" ? "same-origin" : "omit";
  const baseApi = createClient<paths>({
    baseUrl: apiUrl,
    credentials,
    redirect: "error",
    fetch: async (request) => {
      // Native implementations can reject with Error rather than TypeError.
      // No response means an unavailable read or uncertain write, not an auth denial.
      // The transport never retries or changes the original command.
      try {
        return await fetch(request);
      } catch {
        throw new ServiceError(503);
      }
    },
  });
  // React Native's whatwg-fetch injects a cache-busting `?_=<timestamp>` query
  // parameter for `cache: 'no-store' | 'no-cache'`, which strict endpoints reject
  // with 400 invalid_input. Strip those modes on native and send Cache-Control instead.
  const normalizeNativeInit = <T extends Record<string, unknown> | undefined>(
    init: T,
  ): T => {
    if (!init || (init.cache !== "no-store" && init.cache !== "no-cache")) {
      return init;
    }
    const { cache, headers: rawHeaders, ...rest } = init;
    const merged = new Headers(rawHeaders as HeadersInit | undefined);
    if (!merged.has("Cache-Control")) {
      merged.set("Cache-Control", String(cache));
    }
    return { ...rest, headers: merged } as unknown as T;
  };
  const wrapNative = <F extends (...args: never[]) => unknown>(fn: F): F =>
    ((url: unknown, init?: Record<string, unknown>) =>
      (fn as unknown as (u: unknown, i?: Record<string, unknown>) => unknown)(
        url,
        normalizeNativeInit(init),
      )) as unknown as F;
  const api: typeof baseApi =
    mode === "native"
      ? {
          ...baseApi,
          GET: wrapNative(baseApi.GET),
          POST: wrapNative(baseApi.POST),
          PUT: wrapNative(baseApi.PUT),
          DELETE: wrapNative(baseApi.DELETE),
          PATCH: wrapNative(baseApi.PATCH),
          HEAD: wrapNative(baseApi.HEAD),
          OPTIONS: wrapNative(baseApi.OPTIONS),
        }
      : baseApi;
  function requireSession(s: Session) {
    if (s.mode !== mode || (s.mode === "native" && !validToken(s.token)))
      throw new ServiceError(401);
  }
  const contexts = new WeakMap<Session, string>();
  const headers = (s: Session) => {
    requireSession(s);
    const scope = contexts.get(s);
    return {
      ...(s.mode === "native" ? { "X-Session-Token": s.token } : {}),
      ...(scope ? { "X-Merchant-Context": scope } : {}),
    };
  };
  function writeHeaders(s: Session) {
    return headers(s);
  }
  function customerOrderHeaders(s: Session) {
    return { ...writeHeaders(s) };
  }
  async function bounded<T>(
    run: (signal: AbortSignal) => Promise<T>,
    timeoutMs = 10000,
  ): Promise<T> {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    try {
      return await run(controller.signal);
    } catch (error) {
      if (controller.signal.aborted) throw new ServiceError(503);
      throw error;
    } finally {
      clearTimeout(timer);
    }
  }
  async function list(s: Session, signal: AbortSignal): Promise<Store[]> {
    const r = await api.GET("/stores", { signal, headers: headers(s) });
    if (!r.response.ok) throw new ServiceError(r.response.status);
    const rows = parseStores(r.data);
    const scope = r.response.headers.get("X-Merchant-Context");
    if (contexts.has(s) && contexts.get(s) !== scope)
      throw new ServiceError(401);
    if (scope && /^[a-f0-9]{64}$/.test(scope)) contexts.set(s, scope);
    return rows;
  }
  async function submitAuthFlow(
    kind: "login" | "registration",
    payload: Record<string, unknown>,
    signal: AbortSignal,
  ): Promise<Session> {
    if (mode === "browser" && kind === "login") {
      const current = await fetch(identityUrl + "/sessions/whoami", {
        signal,
        credentials,
        redirect: "error",
        headers: { Accept: "application/json" },
      });
      if (current.ok) return { mode: "browser" };
      if (current.status !== 401 && current.status !== 403)
        throw new ServiceError(current.status);
    }
    const flow = await fetch(
      identityUrl +
        "/self-service/" +
        kind +
        "/" +
        (mode === "browser" ? "browser" : "api"),
      {
        signal,
        credentials,
        redirect: "error",
        headers: { Accept: "application/json" },
      },
    );
    if (!flow.ok) throw new ServiceError(flow.status);
    const data: unknown = await flow.json();
    if (!record(data) || typeof data.id !== "string")
      throw new ServiceError(503);
    const body: Record<string, unknown> = { ...payload };
    if (mode === "browser") {
      if (!record(data.ui) || !Array.isArray(data.ui.nodes))
        throw new ServiceError(503);
      const node = data.ui.nodes.find(
        (n: unknown) =>
          record(n) &&
          record(n.attributes) &&
          n.attributes.name === "csrf_token",
      );
      if (
        !record(node) ||
        !record(node.attributes) ||
        typeof node.attributes.value !== "string"
      )
        throw new ServiceError(503);
      body.csrf_token = node.attributes.value;
    }
    const r = await fetch(
      identityUrl +
        "/self-service/" +
        kind +
        "?flow=" +
        encodeURIComponent(data.id),
      {
        signal,
        method: "POST",
        credentials,
        redirect: "manual",
        headers: {
          Accept: "application/json",
          "Content-Type": "application/json",
        },
        body: JSON.stringify(body),
      },
    );
    if (mode === "browser") {
      if (!r.ok && r.type !== "opaqueredirect")
        throw new ServiceError(r.status);
      return { mode: "browser" };
    }
    if (!r.ok) throw new ServiceError(r.status);
    const v: unknown = await r.json();
    const native = record(v) ? nativeSessionFromToken(v.session_token) : null;
    if (!native) throw new ServiceError(503);
    return native;
  }
  async function login(
    identifier: string,
    password: string,
    signal: AbortSignal,
  ): Promise<Session> {
    return submitAuthFlow(
      "login",
      { method: "password", identifier, password },
      signal,
    );
  }
  async function register(
    email: string,
    password: string,
    signal: AbortSignal,
  ): Promise<Session> {
    return submitAuthFlow(
      "registration",
      { method: "password", password, traits: { email } },
      signal,
    );
  }
  async function detail(
    s: Session,
    id: number,
    signal: AbortSignal,
  ): Promise<Store> {
    if (!storeId(id)) throw new ServiceError(400);
    const r = await api.GET("/stores/{id}", {
      signal,
      headers: headers(s),
      params: { path: { id } },
    });
    if (!r.response.ok) throw new ServiceError(r.response.status);
    const store = parseStore(r.data);
    if (store.id !== id) throw new ServiceError(503);
    return store;
  }
  async function logout(s: Session, signal: AbortSignal): Promise<void> {
    requireSession(s);
    if (s.mode === "native") {
      const r = await fetch(identityUrl + "/self-service/logout/api", {
        signal,
        method: "DELETE",
        credentials,
        redirect: "error",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ session_token: s.token }),
      });
      if (r.status !== 204 && r.status !== 401)
        throw new ServiceError(r.status);
      return;
    }
    const scope = contexts.get(s);
    if (!scope) throw new ServiceError(403);
    // A lost reply is uncertain. Send once, then read only the bound account.
    try {
      const result = await api.POST("/me/logout", {
        signal, headers: headers(s), params: { header: { "X-Merchant-Context": scope } },
      });
      if (result.response.status === 204) return;
      if ([400, 401, 403].includes(result.response.status)) throw new ServiceError(result.response.status);
    } catch (error) {
      if ((error instanceof ServiceError && error.status !== 503) || signal.aborted) throw error;
    }
    try {
      const current = await api.GET("/me", { signal, headers: headers(s) });
      if (current.response.status === 401) return;
      if (current.response.status === 403) throw new ServiceError(403);
    } catch (error) {
      if (error instanceof ServiceError) throw error;
    }
    throw new ServiceError(503);
  }
  return {
    mode,
    apiUrl,
    identityUrl,
    credentials,
    api,
    requireSession,
    headers,
    contexts,
    writeHeaders,
    customerOrderHeaders,
    bounded,
    list,
    submitAuthFlow,
    login,
    register,
    detail,
    logout,
  };
}
export type ClientContext = ReturnType<typeof createClientContext>;
