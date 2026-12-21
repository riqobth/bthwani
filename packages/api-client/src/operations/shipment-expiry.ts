import type {ClientContext} from '../client-context';
import type {Session,ShipmentExpiryReview} from '../contracts';
import {ServiceError} from '../service-error';
import {isNonNilUuid,record,storeId} from '../validation/primitives';
import {validReviewedLots} from './stock-lots';

export function shipmentExpiryOperations({api,headers,bounded}:ClientContext){
 return {
  stockShipmentExpiryReview:(s:Session,id:number,itemId:number,shipmentId:string,after?:string)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(itemId)||!isNonNilUuid(shipmentId)||(after!==undefined&&!isNonNilUuid(after)))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/items/{itemId}/stock/shipments/{shipmentId}/expiry-review',{
    signal,headers:headers(s),params:{path:{id,itemId,shipmentId},query:{after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const page=r.data;
   if(!record(page)||Object.keys(page).length!==3||page.shipmentId!==shipmentId||!Array.isArray(page.lots)||page.lots.length>100||
    (page.next!==null&&!isNonNilUuid(page.next))||!validReviewedLots(page.lots,page.next,after))throw new ServiceError(503);
   return page as ShipmentExpiryReview;
  })
 };
}
