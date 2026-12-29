import type {ClientContext} from '../../client-context';
import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record,storeId} from '../../validation/primitives';
import type {Session} from '../identity/contracts';

type Schemas=components['schemas'];
export type StoreSuspension=Schemas['StoreSuspension'];
export type SetStoreSuspensionInput=Schemas['SetStoreSuspensionInput'];

const invalid=():never=>{throw new ServiceError(503)};
const revision=(v:unknown):v is string=>typeof v==='string'&&/^(0|[1-9][0-9]*)$/.test(v)&&Number.isSafeInteger(Number(v));
const state=(v:unknown):v is 'active'|'suspended'=>v==='active'||v==='suspended';
const reason=(v:unknown):v is string=>{
 if(typeof v!=='string'||v!==v.trim())return false;
 const characters=[...v];
 return characters.length>=1&&characters.length<=500&&characters.every(c=>{
  const code=c.codePointAt(0)??0;
  return code>=32&&(code<127||code>159);
 });
};

export function validSetStoreSuspensionInput(v:unknown):v is SetStoreSuspensionInput {
 return record(v)&&Object.keys(v).length===4&&isNonNilUuid(v.requestId)&&v.requestId===String(v.requestId).toLowerCase()&&
  revision(v.revision)&&Number(v.revision)<Number.MAX_SAFE_INTEGER&&state(v.state)&&reason(v.reason);
}

function suspension(v:unknown,id:number):StoreSuspension {
 if(!record(v)||Object.keys(v).length!==4||v.storeId!==id||!revision(v.revision)||!state(v.state)||
  (v.revision==='0'?v.state!=='active'||v.reason!==null:!reason(v.reason)))return invalid();
 return v as StoreSuspension;
}

export function storeSuspensionOperations({api,headers,writeHeaders,bounded}:ClientContext) {
 return {
  operatorStoreSuspension:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/operator/stores/{id}/order-intake',{signal,cache:'no-store',headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return suspension(r.data,id);
  }),
  setStoreSuspension:(s:Session,id:number,b:SetStoreSuspensionInput)=>bounded(async signal=>{
   if(!storeId(id)||!validSetStoreSuspensionInput(b))throw new ServiceError(400);
   const r=await api.PUT('/operator/stores/{id}/order-intake',{signal,headers:writeHeaders(s),params:{path:{id}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=suspension(r.data,id);
   if(Number(result.revision)!==Number(b.revision)+1||result.state!==b.state||result.reason!==b.reason)return invalid();
   return result;
  }),
 };
}
