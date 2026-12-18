import type {ClientContext} from '../client-context';
import type {Session} from '../contracts';
import {ServiceError} from '../service-error';
import {record} from '../validation/primitives';

export type AccountSession={id:string;authenticatedAt:string;expiresAt:string};
export type AccountSessionPage={items:AccountSession[];next?:string};
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
function date(value:unknown):value is string{
 return typeof value==='string'&&value.length<=40&&Number.isFinite(Date.parse(value));
}
export function identitySessionOperations(context:ClientContext){
 const {bounded,requireSession,identityUrl,credentials}=context;
 function headers(s:Session):Record<string,string>{
  requireSession(s);
  return {Accept:'application/json',...(s.mode==='native'?{'X-Session-Token':s.token}:{})};
 }
 return {
  accountSessions:(s:Session,token?:string)=>bounded(async(signal):Promise<AccountSessionPage>=>{
   if(token!==undefined&&(!/^[1-9][0-9]{0,2}$/.test(token)||Number(token)>200))throw new ServiceError(400);
   const h=headers(s);
   const current=await fetch(`${identityUrl}/sessions/whoami`,{signal,credentials,redirect:'error',headers:h});
   if(!current.ok)throw new ServiceError(current.status);
   const me:unknown=await current.json();
   if(!record(me)||typeof me.id!=='string'||!uuid.test(me.id)||!record(me.identity)||typeof me.identity.id!=='string'||!uuid.test(me.identity.id))throw new ServiceError(503);
   // The pinned Kratos session handler uses SQL pagination with one-based pages.
   const page=token?Number(token):1;
   const query=new URLSearchParams({per_page:'5',page:String(page)});
   const response=await fetch(`${identityUrl}/sessions?${query}`,{signal,credentials,redirect:'error',headers:h});
   if(!response.ok)throw new ServiceError(response.status);
   const data:unknown=await response.json();
   if(!Array.isArray(data)||data.length>100)throw new ServiceError(503);
   const items:AccountSession[]=[];
   for(const row of data){
    if(!record(row)||!record(row.identity)||row.identity.id!==me.identity.id||typeof row.id!=='string'||!uuid.test(row.id)||!date(row.authenticated_at)||!date(row.expires_at))throw new ServiceError(503);
    if(row.id!==me.id)items.push({id:row.id,authenticatedAt:row.authenticated_at,expiresAt:row.expires_at});
   }
   if(data.length===5&&page>=200)throw new ServiceError(503);
   const next=data.length===5?String(page+1):undefined;
   return {items,...(next?{next}:{})};
  }),
  revokeAccountSession:(s:Session,id:string)=>bounded(async(signal)=>{
   if(!uuid.test(id))throw new ServiceError(400);
   const result=await fetch(`${identityUrl}/sessions/${id}`,{signal,credentials,redirect:'error',method:'DELETE',headers:headers(s)});
   if(!result.ok)throw new ServiceError(result.status);
  })
 };
}
