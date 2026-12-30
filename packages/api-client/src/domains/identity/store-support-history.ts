import type {ClientContext} from '../../client-context';
import type {Session} from './contracts';
import {ServiceError} from '../../service-error';
import {record,storeId,isTimestamp} from '../../validation/primitives';
export type StoreSupportRead = {id:number;caseId:number;supportPersonId:number;recordedAt:string};
export type StoreSupportHistory = {reads:StoreSupportRead[];nextId:number|null};
export type StoreSupportRequestReceipt = {caseId:number;storeId:number;supportPersonId:number;requestedAt:string};
const bad=():never=>{throw new ServiceError(503)};
const id=(v:unknown)=>{if(!storeId(v))throw new ServiceError(400)};
export function storeSupportHistoryOperations({api,writeHeaders,bounded}:ClientContext){
 return {
  requestStoreSupportAccess:(s:Session,caseId:number)=>bounded(async signal=>{
   id(caseId);
   const r=await api.POST('/operator/support/cases/{id}/store-access/request',{signal,headers:writeHeaders(s),params:{path:{id:caseId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=r.data as unknown;
   if(!record(p)||Object.keys(p).length!==4||p.caseId!==caseId||!storeId(p.storeId)||!storeId(p.supportPersonId)||!isTimestamp(p.requestedAt))return bad();
   return p as StoreSupportRequestReceipt;
  }),
  storeSupportReadHistory:(s:Session,store:number,grantId:number,beforeId?:number)=>bounded(async signal=>{
   id(store);id(grantId);if(beforeId!==undefined)id(beforeId);
   const r=await api.GET('/stores/{id}/support-access/{grantId}/reads',{signal,headers:writeHeaders(s),params:{path:{id:store,grantId},query:{beforeId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=r.data as unknown;
   if(!record(p)||Object.keys(p).length!==2||!Array.isArray(p.reads)||p.reads.length>100||(p.nextId!==null&&!storeId(p.nextId)))return bad();
   for(const x of p.reads)if(!record(x)||Object.keys(x).length!==4||!storeId(x.id)||!storeId(x.caseId)||!storeId(x.supportPersonId)||!isTimestamp(x.recordedAt))return bad();
   return p as StoreSupportHistory;
  })
 };
}
