import type { ClientContext } from "../../client-context";
import type {Session,SetCaptainStateInput,SetMerchantStateInput} from './contracts';
import { ServiceError } from "../../service-error";
import {
merchantStates,
parseAccountProfile,
parseCaptainAccount,
parseCaptainAccounts,
parseMerchantAccount,
parseMerchantAccounts,
} from "./identity-validation";
import { record,storeId } from "../../validation/primitives";
const providerIdentityId = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
async function matchesBrowserIdentity(id:unknown,scope:string|undefined):Promise<boolean>{
  if(typeof id!=='string'||!providerIdentityId.test(id)||!scope||!globalThis.crypto?.subtle)return false;
  const bytes=await globalThis.crypto.subtle.digest('SHA-256',new TextEncoder().encode('merchant-draft:'+id.toLowerCase()));
  const actual=Array.from(new Uint8Array(bytes),b=>b.toString(16).padStart(2,'0')).join('');
  return actual===scope;
}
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
        if (saved.personId !== personId || saved.active !== body.active || (body.service !== undefined && saved.service !== body.service))
          throw new ServiceError(503);
        return saved;
      }),
    logoutRecoveredIdentity:(identityId:string)=>bounded(async(signal)=>{
      if(context.mode!=='browser'||!providerIdentityId.test(identityId))throw new ServiceError(400);
      const session:Session={mode:'browser'};
      const result=await api.GET('/me',{signal,headers:headers(session)});
      // A previous logout may have completed despite a lost response.
      if(result.response.status===401)return;
      if(!result.response.ok&&result.response.status!==404)throw new ServiceError(result.response.status);
      const scope=result.response.headers.get('X-Merchant-Context');
      if(!scope||!await matchesBrowserIdentity(identityId,scope))throw new ServiceError(403);
      contexts.set(session,scope);
      // The server checks this scope again before revoking the current session.
      await logout(session,signal);
    }),
    revokeOtherSessions:(s:Session)=>bounded(async(signal)=>{
      requireSession(s);
      const scope=contexts.get(s);
      if(!scope)throw new ServiceError(403);
      const result=await api.POST('/me/sessions/revoke-others',{signal,headers:writeHeaders(s),params:{header:{'X-Merchant-Context':scope}}});
      if(!result.response.ok)throw new ServiceError(result.response.status);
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
       // Kratos binds the settings flow to its identity and checks it against
       // the submitting session. Verify that identity before sending a secret.
       if(!record(data.identity)||!await matchesBrowserIdentity(data.identity.id,contexts.get(s)))throw new ServiceError(403);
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

export type AccountSession = { id: string; authenticatedAt: string; expiresAt: string };
export type AccountSessionPage = { items: AccountSession[]; next?: string };
const sessionUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function sessionDate(value: unknown): value is string {
  return typeof value === "string" && value.length <= 40 && Number.isFinite(Date.parse(value));
}
export function identitySessionOperations(context: ClientContext) {
  const { bounded, requireSession, api, contexts, headers, writeHeaders } = context;
  function boundScope(s: Session): string {
    requireSession(s);
    const scope=contexts.get(s);
    if(!scope) throw new ServiceError(403);
    return scope;
  }
  return {
    accountSessions: (s: Session, token?: string) =>
      bounded(async (signal): Promise<AccountSessionPage> => {
        if (token !== undefined && (!/^[1-9][0-9]{0,2}$/.test(token) || Number(token) > 200))
          throw new ServiceError(400);
        const scope=boundScope(s);
        const response=await api.GET("/me/sessions",{
          signal,headers:headers(s),params:{header:{"X-Merchant-Context":scope},query:{page:token?Number(token):1}}
        });
        if(!response.response.ok) throw new ServiceError(response.response.status);
        const data:unknown=response.data;
        if(!record(data)||!Array.isArray(data.items)||data.items.length>5||
          (data.next!==undefined && (typeof data.next!=='string'||!/^[1-9][0-9]{0,2}$/.test(data.next)||Number(data.next)>200)))
          throw new ServiceError(503);
        const items:AccountSession[]=[];
        const seen=new Set<string>();
        for(const row of data.items){
          if(!record(row)||typeof row.id!=='string'||!sessionUuid.test(row.id)||seen.has(row.id)||
            !sessionDate(row.authenticatedAt)||!sessionDate(row.expiresAt)) throw new ServiceError(503);
          seen.add(row.id);
          items.push({id:row.id,authenticatedAt:row.authenticatedAt,expiresAt:row.expiresAt});
        }
        return {items,...(typeof data.next==='string'?{next:data.next}:{})};
      }),
    revokeAccountSession: (s: Session, id: string) =>
      bounded(async (signal) => {
        if (!sessionUuid.test(id)) throw new ServiceError(400);
        const scope=boundScope(s);
        const result=await api.DELETE("/me/sessions/{id}",{
          signal,headers:writeHeaders(s),params:{path:{id},header:{"X-Merchant-Context":scope}}
        });
        if(!result.response.ok) throw new ServiceError(result.response.status);
      }),
  };
}
