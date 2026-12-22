import createClient from "openapi-fetch";
import type { Session,Store } from "./contracts";
import type { paths } from "./generated/api.generated";
import { ServiceError } from "./service-error";
import { nativeSessionFromToken } from "./validation/identity";
import {
record,
serviceOrigin,
storeId,
validToken,
} from "./validation/primitives";
import { parseStore,parseStores } from "./validation/stores";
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
  const api = createClient<paths>({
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
    return { ...writeHeaders(s), "X-BTHWANI-Order-Payment": "cash-coverage-v1" };
  }
  async function bounded<T>(
    run: (signal: AbortSignal) => Promise<T>,
  ): Promise<T> {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 10000);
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
    // A lost logout reply is an uncertain command result, not evidence that
    // the session survived. Send the command once and verify the identity
    // authority directly; Store-role reads cannot qualify provider revocation.
    try {
      const flow = await fetch(identityUrl + "/self-service/logout/browser", {
        signal,
        credentials,
        redirect: "error",
        cache: "no-store",
        headers: { Accept: "application/json" },
      });
      if (flow.status !== 401) {
        if (!flow.ok) throw new ServiceError(flow.status);
        const v: unknown = await flow.json();
        if (!record(v) || typeof v.logout_url !== "string")
          throw new ServiceError(503);
        const target = new URL(v.logout_url, identityUrl);
        if (
          target.origin !== new URL(identityUrl).origin ||
          target.pathname !== "/self-service/logout"
        )
          throw new ServiceError(503);
        const r = await fetch(target.toString(), {
          signal,
          credentials,
          redirect: "manual",
          cache: "no-store",
        });
        if (!r.ok && r.type !== "opaqueredirect")
          throw new ServiceError(r.status);
      }
    } catch (error) {
      if (signal.aborted) throw error;
      // Do not retry a possibly committed logout. Continue only to readback.
    }
    try {
      const session = await fetch(identityUrl + "/sessions/whoami", {
        signal,
        credentials,
        redirect: "error",
        cache: "no-store",
        headers: { Accept: "application/json" },
      });
      if (session.status === 401) return;
    } catch {
      // A missing response is not a confirmed revocation.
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
