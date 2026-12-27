import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {record} from '../../validation/primitives';

export type OrderQualification={verifiedSuccessfulOrderCount:number;requiresReview:boolean};

export function orderQualificationOperations({api,bounded,contexts,headers}:ClientContext){
 return {
  orderQualification:(session:Session)=>bounded(async(signal):Promise<OrderQualification>=>{
   const scope=contexts.get(session);
   if(!scope)throw new ServiceError(403);
   const response=await api.GET('/me/order-qualification',{
    signal,headers:headers(session)
   });
   if(!response.response.ok)throw new ServiceError(response.response.status);
   const value:unknown=response.data;
   if(!record(value)||Object.keys(value).length!==2||
    typeof value.verifiedSuccessfulOrderCount!=='number'||
    !Number.isSafeInteger(value.verifiedSuccessfulOrderCount)||
    value.verifiedSuccessfulOrderCount<0||value.verifiedSuccessfulOrderCount>3||
    typeof value.requiresReview!=='boolean')throw new ServiceError(503);
   return {verifiedSuccessfulOrderCount:value.verifiedSuccessfulOrderCount,requiresReview:value.requiresReview};
  })
 };
}
