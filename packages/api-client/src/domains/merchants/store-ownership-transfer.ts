import type {ClientContext} from '../../client-context';
import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record,storeId,validDraftText} from '../../validation/primitives';
import type {Session} from '../identity/contracts';

type Schemas=components['schemas'];
export type StoreOwnershipTransferStatus=Schemas['StoreOwnershipTransferStatus'];
export type StoreOwnershipTransferInput=Schemas['StoreOwnershipTransferInput'];
export type StoreOwnershipTransferReceipt=Schemas['StoreOwnershipTransferReceipt'];
const revision=(v:unknown):v is string=>typeof v==='string'&&/^(0|[1-9][0-9]*)$/.test(v)&&Number.isSafeInteger(Number(v));
const uuid=(v:unknown):v is string=>isNonNilUuid(v)&&v===String(v).toLowerCase();
const reason=(v:unknown):v is string=>typeof v==='string'&&v===v.trim()&&[...v].length>=1&&[...v].length<=500&&validDraftText(v);
const refs=['fromVerificationRef','fromConsentRef','toVerificationRef','toConsentRef','obligationsReviewRef'] as const;
const invalid=():never=>{throw new ServiceError(503)};
export function validStoreOwnershipTransferInput(v:unknown):v is StoreOwnershipTransferInput {
 return record(v)&&Object.keys(v).length===10&&uuid(v.requestId)&&revision(v.revision)&&Number(v.revision)<Number.MAX_SAFE_INTEGER&&
  storeId(v.fromMerchantId)&&storeId(v.toMerchantId)&&v.fromMerchantId!==v.toMerchantId&&reason(v.reason)&&refs.every(k=>uuid(v[k]));
}
function receipt(v:unknown,id:number):StoreOwnershipTransferReceipt {
 if(!record(v)||Object.keys(v).length!==13||v.storeId!==id||!uuid(v.requestId)||!revision(v.revision)||Number(v.revision)<1||
  !storeId(v.fromMerchantId)||!storeId(v.toMerchantId)||v.fromMerchantId===v.toMerchantId||!storeId(v.actorPersonId)||
  !reason(v.reason)||typeof v.recordedAt!=='string'||!Number.isFinite(Date.parse(v.recordedAt))||!refs.every(k=>uuid(v[k])))return invalid();
 return v as StoreOwnershipTransferReceipt;
}
export type StoreOwnershipTransferProposal = Schemas['StoreOwnershipTransferProposal'];
export type StoreOwnershipTransferProposalInput = Schemas['StoreOwnershipTransferProposalInput'];
export function validStoreOwnershipTransferProposalInput(v:unknown):v is StoreOwnershipTransferProposalInput {
 return record(v)&&Object.keys(v).length===9&&typeof v.obligationsSnapshot==='string'&&validSnapshot(v.obligationsSnapshot)&&uuid(v.requestId)&&revision(v.revision)&&Number(v.revision)<Number.MAX_SAFE_INTEGER&&
  storeId(v.fromMerchantId)&&storeId(v.toMerchantId)&&v.fromMerchantId!==v.toMerchantId&&reason(v.reason)&&
  uuid(v.fromVerificationRef)&&uuid(v.toVerificationRef)&&uuid(v.obligationsReviewRef);
}
export function validSnapshot(s:unknown):s is string {
 if(typeof s!=='string'||s.length>1000000)return false;
 try {const v:unknown=JSON.parse(s);return record(v)&&['orders','cashCustody','unpaidInvoices'].every(k=>Array.isArray(v[k])&&(v[k] as unknown[]).every(row=>record(row)&&Object.values(row).every(x=>typeof x==='string'||typeof x==='number')));}
 catch{return false}
}
function proposal(v:unknown):StoreOwnershipTransferProposal {
 if(!record(v)||Object.keys(v).length!==15||typeof v.storeName!=='string'||!v.storeName||!validSnapshot(v.obligationsSnapshot)||!storeId(v.storeId)||!storeId(v.verifiedByPersonId)||
  typeof v.createdAt!=='string'||!Number.isFinite(Date.parse(v.createdAt))||
  !(v.fromConsentRef===null||uuid(v.fromConsentRef))||!(v.toConsentRef===null||uuid(v.toConsentRef)))return invalid();
 const {storeName: _name,obligationsSnapshot: _snapshot,storeId: _store,verifiedByPersonId: _actor,createdAt: _time,fromConsentRef: _from,toConsentRef: _to,...input}=v;
 if(!validStoreOwnershipTransferProposalInput({...input,obligationsSnapshot:_snapshot}))return invalid();
 return v as StoreOwnershipTransferProposal;
}
export function storeOwnershipTransferOperations({api,headers,writeHeaders,bounded}:ClientContext) {
 return {
  storeOwnershipTransferObligations:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/operator/stores/{storeId}/ownership-transfer/obligations',{signal,cache:'no-store',headers:headers(s),params:{path:{storeId:id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==3||v.storeId!==id||!revision(v.revision)||!validSnapshot(v.obligationsSnapshot))return invalid();
   return v as Schemas['StoreOwnershipTransferObligations'];
  }),
  proposeStoreOwnershipTransfer:(s:Session,id:number,b:StoreOwnershipTransferProposalInput)=>bounded(async signal=>{
   if(!storeId(id)||!validStoreOwnershipTransferProposalInput(b))throw new ServiceError(400);
   const r=await api.POST('/operator/stores/{storeId}/ownership-transfer/proposals',{signal,headers:writeHeaders(s),params:{path:{storeId:id}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=proposal(r.data);
   if(p.storeId!==id||Object.keys(b).some(k=>p[k as keyof typeof b]!==b[k as keyof typeof b]))return invalid();
   return p;
  }),
  storeOwnershipTransferProposal:(s:Session,id:number,requestId:string)=>bounded(async signal=>{
   if(!storeId(id)||!uuid(requestId))throw new ServiceError(400);
   const r=await api.GET('/operator/stores/{storeId}/ownership-transfer/proposals/{requestId}',{signal,cache:'no-store',headers:headers(s),params:{path:{storeId:id,requestId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=proposal(r.data);if(p.storeId!==id||p.requestId!==requestId)return invalid();return p;
  }),
  merchantStoreOwnershipTransferProposal:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/merchant/store-ownership-transfer/proposal',{signal,cache:'no-store',headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);return proposal(r.data);
  }),
  consentStoreOwnershipTransfer:(s:Session,requestId:string)=>bounded(async signal=>{
   if(!uuid(requestId))throw new ServiceError(400);
   const r=await api.POST('/merchant/store-ownership-transfer/proposals/{requestId}/consent',{signal,headers:writeHeaders(s),params:{path:{requestId}},body:{accept:true}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=proposal(r.data);if(p.requestId!==requestId)return invalid();return p;
  }),
  operatorStoreOwnershipTransfer:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/operator/stores/{storeId}/ownership-transfer',{signal,cache:'no-store',headers:headers(s),params:{path:{storeId:id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==5||v.storeId!==id||!storeId(v.ownerMerchantId)||!revision(v.revision)||
    !Array.isArray(v.blockers)||!v.blockers.every(x=>typeof x==='string'))return invalid();
   const last=v.lastReceipt===null?null:receipt(v.lastReceipt,id);
   if((v.revision==='0')!==(last===null)||last&&last.revision!==v.revision)return invalid();
   return v as StoreOwnershipTransferStatus;
  }),
  storeOwnershipTransferReceipt:(s:Session,id:number,requestId:string)=>bounded(async signal=>{
   if(!storeId(id)||!uuid(requestId))throw new ServiceError(400);
   const r=await api.GET('/operator/stores/{storeId}/ownership-transfer/{requestId}',{signal,cache:'no-store',headers:headers(s),params:{path:{storeId:id,requestId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=receipt(r.data,id); if(result.requestId!==requestId)return invalid(); return result;
  }),
  transferStoreOwnership:(s:Session,id:number,b:StoreOwnershipTransferInput)=>bounded(async signal=>{
   if(!storeId(id)||!validStoreOwnershipTransferInput(b))throw new ServiceError(400);
   const r=await api.POST('/operator/stores/{storeId}/ownership-transfer',{signal,headers:writeHeaders(s),params:{path:{storeId:id}},body:b});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=receipt(r.data,id);
   if(result.requestId!==b.requestId||result.fromMerchantId!==b.fromMerchantId||result.toMerchantId!==b.toMerchantId||
    Number(result.revision)!==Number(b.revision)+1||result.reason!==b.reason||!refs.every(k=>result[k]===b[k]))return invalid();
   return result;
  }),
 };
}
