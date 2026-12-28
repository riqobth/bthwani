import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,storeId,trimmedText} from '../../validation/primitives';
import {parseProductReportPage,parseProductReportReview,validReportVersion,type ProductReportDecision} from './product-report-contract';

export function productReportOperations({api,writeHeaders,bounded}:ClientContext){
 return {
  operatorProductReports:(s:Session,before?:number)=>bounded(async signal=>{
   if(before!==undefined&&!storeId(before))throw new ServiceError(400);
   const r=await api.GET('/operator/catalogue/product-reports',{signal,headers:writeHeaders(s),params:{query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseProductReportPage(r.data,before);
  }),
  reviewProductReport:(s:Session,id:number,requestId:string,version:string,decision:ProductReportDecision,reason:string)=>bounded(async signal=>{
   if(!storeId(id)||!isNonNilUuid(requestId)||requestId!==requestId.toLowerCase()||!validReportVersion(version)||
    !['confirmed','no_change'].includes(decision))throw new ServiceError(400);
   trimmedText(reason,1000,400);
   const r=await api.POST('/operator/catalogue/product-reports/{id}/decision',{signal,headers:writeHeaders(s),
    params:{path:{id}},body:{requestId,version,decision,reason}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=parseProductReportReview(r.data);
   if(result.caseId!==id||result.version!==version||result.decision!==decision||result.reason!==reason)throw new ServiceError(503);
   return result;
  })
 };
}
