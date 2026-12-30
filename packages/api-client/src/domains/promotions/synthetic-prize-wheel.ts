import type {ClientContext} from '../../client-context';
import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record} from '../../validation/primitives';
import type {Session} from '../identity/contracts';

export type SyntheticPrizeWheelBudgetUpdate=components['schemas']['SyntheticPrizeWheelBudgetUpdate'];
export type SyntheticPrizeWheelState=components['schemas']['SyntheticPrizeWheelState'];
const integer=(n:unknown,min:number,max:number):n is number=>typeof n==='number'&&Number.isSafeInteger(n)&&n>=min&&n<=max;
export function parseSyntheticPrizeWheel(v:unknown):SyntheticPrizeWheelState {
 if(!record(v)||!integer(v.budgetPoints,1,1000000)||!integer(v.budgetRevision,0,2147483647)||!integer(v.awardedPoints,0,v.budgetPoints)||
  v.remainingPoints!==v.budgetPoints-v.awardedPoints||!Array.isArray(v.odds)||v.odds.length!==3||
  !v.odds.every(t=>record(t)&&integer(t.points,0,1000000)&&integer(t.chancesBps,1,10000))||
  v.odds.reduce((n,t)=>n+t.chancesBps,0)!==10000||
  (v.result!==undefined&&(!record(v.result)||v.result.syntheticOnly!==true||v.result.commercialActivationPending!==true||
   !integer(v.result.prizeUnits,0,1000000)||!integer(v.result.remainingBudgetUnits,0,1000000)))) throw new ServiceError(503);
 return v as SyntheticPrizeWheelState;
}
export function syntheticPrizeWheelOperations({api,writeHeaders,bounded}:ClientContext){
 return {
  readSyntheticPrizeWheel:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/development/delivery-study/wheel',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseSyntheticPrizeWheel(r.data);
  }),
  spinSyntheticPrizeWheel: (s: Session) => bounded(async signal => {
   const r = await api.POST('/development/delivery-study/wheel-spin', {
    signal,
    headers: writeHeaders(s),
   });
   if (!r.response.ok) throw new ServiceError(r.response.status);
   const data = r.data;
   if (data?.syntheticOnly !== true || data.commercialActivationPending !== true ||
    !integer(data.prizeUnits,0,1000000) || !integer(data.remainingBudgetUnits,0,1000000)) {
    throw new ServiceError(503);
   }
   return data;
  }),
  setOperatorSyntheticPrizeWheelBudget:(s:Session,body:SyntheticPrizeWheelBudgetUpdate)=>bounded(async signal=>{
   if(!isNonNilUuid(body.requestId)||body.requestId!==body.requestId.toLowerCase()||
    !integer(body.expectedRevision,0,2147483646)||!integer(body.budgetPoints,1,1000000))throw new ServiceError(400);
   const r=await api.PUT('/operator/development/prize-wheel/budget',{signal,headers:writeHeaders(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const state=parseSyntheticPrizeWheel(r.data);
   if(state.result)throw new ServiceError(503);
   return state;
  }),
  readOperatorSyntheticPrizeWheel:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/operator/development/prize-wheel',{signal,headers:writeHeaders(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const state=parseSyntheticPrizeWheel(r.data);
   if(state.result)throw new ServiceError(503);
   return state;
  }),
 };
}
