import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {record,storeId,isTimestamp,validDraftText} from '../../validation/primitives';
import {parseTrackingShareState,validTrackingToken} from '../../validation/tracking-share';

type Schemas=components['schemas'];
export type PassengerRideTrackingState=Schemas['PassengerRideTrackingState'];
export type ChangePassengerRideTracking=Schemas['ChangePassengerRideTracking'];
export type PublicPassengerRideTracking=Schemas['PublicPassengerRideTracking'];
function address(v:unknown):v is string{
 return typeof v==='string'&&v.trim()===v&&Array.from(v).length>=1&&Array.from(v).length<=240&&validDraftText(v);
}
export function passengerTrackingOperations({api,headers,bounded}:ClientContext){
 return {
  customerPassengerRideTracking:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/me/passenger-ride-tracking/{id}',{signal,cache:'no-store',headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseTrackingShareState(r.data);
  }),
  changeCustomerPassengerRideTracking:(s:Session,id:number,input:ChangePassengerRideTracking)=>bounded(async signal=>{
   if(!storeId(id)||!Number.isSafeInteger(input.expectedVersion)||input.expectedVersion<0||
    (input.action==='create'?(!validTrackingToken(input.token)||!storeId(input.rideRevision)||!address(input.pickupAddress)||!address(input.dropoffAddress)||(input.intermediateAddress!=null&&!address(input.intermediateAddress))):input.action!=='revoke'))throw new ServiceError(400);
   const r=await api.PUT('/me/passenger-ride-tracking/{id}',{signal,cache:'no-store',headers:headers(s),params:{path:{id}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=parseTrackingShareState(r.data);
   if(result.version!==input.expectedVersion+1||result.active!==(input.action==='create'))throw new ServiceError(503);
   return result;
  }),
  publicPassengerRideTracking:(token:string)=>bounded(async signal=>{
   if(!validTrackingToken(token))throw new ServiceError(404);
   const r=await api.POST('/public/passenger-ride-tracking',{signal,cache:'no-store',body:{token}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==5||!['assigned','arrived','in_progress'].includes(String(v.status))||
    !address(v.pickupAddress)||!address(v.dropoffAddress)||(v.intermediateAddress!==null&&!address(v.intermediateAddress))||!isTimestamp(v.expiresAt))throw new ServiceError(404);
   return v as PublicPassengerRideTracking;
  })
 };
}
