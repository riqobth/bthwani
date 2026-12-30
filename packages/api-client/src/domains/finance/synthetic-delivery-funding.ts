import type {ClientContext} from '../../client-context';
import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record} from '../../validation/primitives';
import type {Session} from '../identity/contracts';

export type SyntheticDeliveryFundingState=components['schemas']['SyntheticDeliveryFundingState'];
export type SyntheticDeliveryFundingUpdate=components['schemas']['SyntheticDeliveryFundingUpdate'];
const integer=(v:unknown,min:number,max:number):v is number=>
 typeof v==='number'&&Number.isSafeInteger(v)&&v>=min&&v<=max;

export function parseSyntheticDeliveryFunding(v:unknown):SyntheticDeliveryFundingState {
 if(!record(v)||Object.keys(v).length!==4||v.currency!=='YER'||!integer(v.revision,1,2147483647)||
  !integer(v.capMinor,1,Number.MAX_SAFE_INTEGER)||!integer(v.reservedMinor,0,v.capMinor))throw new ServiceError(503);
 return v as SyntheticDeliveryFundingState;
}

export function syntheticDeliveryFundingOperations({api,writeHeaders,bounded}:ClientContext){
 return {
  readSyntheticDeliveryFunding:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/finance/synthetic-delivery-funding',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseSyntheticDeliveryFunding(r.data);
  }),
  setSyntheticDeliveryFunding:(s:Session,body:SyntheticDeliveryFundingUpdate)=>bounded(async signal=>{
   if(!isNonNilUuid(body.requestId)||body.requestId!==body.requestId.toLowerCase()||
    !integer(body.expectedRevision,1,2147483646)||!integer(body.capMinor,1,Number.MAX_SAFE_INTEGER))throw new ServiceError(400);
   const r=await api.PUT('/operator/finance/synthetic-delivery-funding',{signal,headers:writeHeaders(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const state=parseSyntheticDeliveryFunding(r.data);
   if(state.revision<body.expectedRevision+1)throw new ServiceError(503);
   return state;
  }),
 };
}
