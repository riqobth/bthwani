import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {record,storeId} from '../../validation/primitives';

function score(v:unknown):v is number{return typeof v==='number'&&Number.isInteger(v)&&v>=1&&v<=5}
function revision(v:unknown):v is string{
 return typeof v==='string'&&/^[1-9][0-9]{0,18}$/.test(v)&&BigInt(v)<9223372036854775807n;
}
export function deliveryRatingOperations({api,writeHeaders,headers,bounded}:ClientContext){
 return {
  orderDeliveryRating:(s:Session,id:number,input?:{score:number;revision?:string})=>bounded(async(signal)=>{
   if(!storeId(id)||input&&(!score(input.score)||input.revision!==undefined&&!revision(input.revision)))throw new ServiceError(400);
   const params={path:{id}},auth=writeHeaders(s);
   const r=input?await api.PUT('/me/order-delivery-ratings/{id}',{signal,headers:auth,params,body:input}):
    await api.GET('/me/order-delivery-ratings/{id}',{signal,headers:auth,params});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=r.data;
   if(!record(v)||Object.keys(v).length!==4||v.orderId!==id||typeof v.eligible!=='boolean'||
    !(v.score===null&&v.revision===null||v.eligible&&score(v.score)&&revision(v.revision))||
    input&&(!v.eligible||v.score!==input.score))throw new ServiceError(503);
   return v;
  }),
  captainDeliveryRating:(s:Session,id:number)=>bounded(async(signal)=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/captain/delivery-ratings/{id}',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=r.data;
   if(!record(v)||Object.keys(v).length!==2||v.orderId!==id||!(v.score===null||score(v.score)))throw new ServiceError(503);
   return v;
  }),
 };
}
