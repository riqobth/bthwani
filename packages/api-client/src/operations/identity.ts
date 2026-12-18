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
import { record,storeId } from "../validation/primitives";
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
    identityUrl,credentials,requireSession,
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
    revokeOtherSessions:(s:Session)=>bounded(async(signal)=>{
      requireSession(s);
      const headers:Record<string,string>=s.mode==='native'?{'X-Session-Token':s.token}:{};
      const result=await fetch(identityUrl+'/sessions',{
       signal,method:'DELETE',credentials,redirect:'error',headers:{Accept:'application/json',...headers}
      });
      if(!result.ok)throw new ServiceError(result.status);
    }),
    changePassword:(s:Session,password:string)=>bounded(async(signal)=>{
      requireSession(s);
      if(!password||password.length>1024)throw new ServiceError(400);
      const native=s.mode==='native';
      const headers:Record<string,string>={Accept:'application/json',...(native?{'X-Session-Token':s.token}:{})};
      const flow=await fetch(identityUrl+'/self-service/settings/'+(native?'api':'browser'),{
       signal,credentials,redirect:'error',headers
      });
      if(!flow.ok)throw new ServiceError(flow.status);
      const data:unknown=await flow.json();
      if(!record(data)||typeof data.id!=='string'||!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(data.id))throw new ServiceError(503);
      const body:Record<string,unknown>={method:'password',password};
      if(!native){
       if(!record(data.ui)||!Array.isArray(data.ui.nodes))throw new ServiceError(503);
       const csrf=data.ui.nodes.find((n:unknown)=>record(n)&&record(n.attributes)&&n.attributes.name==='csrf_token');
       if(!record(csrf)||!record(csrf.attributes)||typeof csrf.attributes.value!=='string')throw new ServiceError(503);
       body.csrf_token=csrf.attributes.value;
      }
      const result=await fetch(identityUrl+'/self-service/settings?flow='+encodeURIComponent(data.id),{
       signal,method:'POST',credentials,redirect:'error',headers:{...headers,'Content-Type':'application/json'},body:JSON.stringify(body)
      });
      if(!result.ok)throw new ServiceError(result.status);
      const response:unknown=await result.json();
      if(!record(response)||response.state!=='success')throw new ServiceError(503);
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
