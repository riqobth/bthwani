import type { ClientContext } from "../client-context";
import type {
Session,
SetCaptainStateInput,
SetMerchantStateInput,
} from "../contracts";
import { ServiceError } from "../service-error";
import {
merchantStates,
parseAccountProfile,
parseCaptainAccount,
parseCaptainAccounts,
parseMerchantAccount,
parseMerchantAccounts,
} from "../validation/identity";
import { storeId } from "../validation/primitives";
export function identityOperations(context: ClientContext) {
  const {
    api,
    headers,
    contexts,
    writeHeaders,
    bounded,
    list,
    login,
    register,
    detail,
    logout,
  } = context;
  return {
    operatorMerchants: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/merchants", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseMerchantAccounts(r.data);
      }),
    setMerchantState: (
      s: Session,
      personId: number,
      body: SetMerchantStateInput,
    ) =>
      bounded(async (signal) => {
        if (!storeId(personId) || !merchantStates.has(body.state))
          throw new ServiceError(400);
        const r = await api.PUT("/operator/merchants/{personId}", {
          signal,
          headers: headers(s),
          params: { path: { personId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseMerchantAccount(r.data);
        if (saved.personId !== personId || saved.state !== body.state)
          throw new ServiceError(503);
        return saved;
      }),
    operatorCaptains: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/captains", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCaptainAccounts(r.data);
      }),
    setCaptainState: (
      s: Session,
      personId: number,
      body: SetCaptainStateInput,
    ) =>
      bounded(async (signal) => {
        if (!storeId(personId) || typeof body.active !== "boolean")
          throw new ServiceError(400);
        const r = await api.PUT("/operator/captains/{personId}", {
          signal,
          headers: headers(s),
          params: { path: { personId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseCaptainAccount(r.data);
        if (saved.personId !== personId || saved.active !== body.active)
          throw new ServiceError(503);
        return saved;
      }),
    register: (email: string, password: string) =>
      bounded((signal) => register(email, password, signal)),
    me: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/me", { signal, headers: writeHeaders(s) });
        if (r.response.ok || r.response.status === 404) {
          const scope = r.response.headers.get("X-Merchant-Context");
          if (contexts.has(s) && contexts.get(s) !== scope)
            throw new ServiceError(401);
          if (scope && /^[a-f0-9]{64}$/.test(scope)) contexts.set(s, scope);
        }
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseAccountProfile(r.data);
      }),
    registerPerson: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.POST("/me/register", {
          signal,
          headers: writeHeaders(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseAccountProfile(r.data);
      }),
    applyMerchant: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.POST("/me/merchant-application", {
          signal,
          headers: writeHeaders(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseAccountProfile(r.data);
      }),
    applyCaptain: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.POST("/me/captain-application", {
          signal,
          headers: writeHeaders(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseAccountProfile(r.data);
      }),
    login: (identifier: string, password: string) =>
      bounded((signal) => login(identifier, password, signal)),
    list: (s: Session) => bounded((signal) => list(s, signal)),
    detail: (s: Session, id: number) =>
      bounded((signal) => detail(s, id, signal)),
    logout: (s: Session) => bounded((signal) => logout(s, signal)),
  };
}
