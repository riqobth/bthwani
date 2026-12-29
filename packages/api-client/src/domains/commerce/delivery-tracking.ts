import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {record,storeId,isTimestamp} from '../../validation/primitives';

type S=components['schemas'];
export type DeliveryTrackingState=S['DeliveryTrackingState'];
export type ChangeDeliveryTracking=S['ChangeDeliveryTracking'];
export type PublicDeliveryTracking=S['PublicDeliveryTracking'];
const tokenValid=(token:unknown):token is string=>typeof token==='string'&&/^[0-9a-f]{64}$/.test(token);
function state(v:unknown):DeliveryTrackingState{
 if(!record(v)||Object.keys(v).length!==3||!Number.isSafeInteger(v.version)||Number(v.version)<0||
  typeof v.active!=='boolean'||(v.version===0?(v.expiresAt!==null||v.active):!isTimestamp(v.expiresAt)))throw new ServiceError(503);
 return v as DeliveryTrackingState;
}
export function deliveryTrackingOperations({api,headers,bounded}:ClientContext){
 return {
  customerDeliveryTracking:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/me/order-delivery-tracking/{id}',{signal,cache:'no-store',headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return state(r.data);
  }),
  changeCustomerDeliveryTracking:(s:Session,id:number,input:ChangeDeliveryTracking)=>bounded(async signal=>{
   if(!storeId(id)||!Number.isSafeInteger(input.expectedVersion)||input.expectedVersion<0||
    (input.action==='create'?!tokenValid(input.token):input.action!=='revoke'||input.token!==undefined))throw new ServiceError(400);
   const r=await api.PUT('/me/order-delivery-tracking/{id}',{signal,cache:'no-store',headers:headers(s),params:{path:{id}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=state(r.data);
   if(result.version!==input.expectedVersion+1||result.active!==(input.action==='create'))throw new ServiceError(503);
   return result;
  }),
  publicDeliveryTracking:(token:string)=>bounded(async signal=>{
   if(!tokenValid(token))throw new ServiceError(404);
   const r=await api.POST('/public/delivery-tracking',{signal,cache:'no-store',body:{token}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v:unknown=r.data;
   if(!record(v)||Object.keys(v).length!==2||!['assigned','in_transit','delivered'].includes(String(v.stage))||
    !isTimestamp(v.expiresAt)||Date.parse(String(v.expiresAt))<=Date.now())throw new ServiceError(404);
   return v as PublicDeliveryTracking;
  })
 };
}
