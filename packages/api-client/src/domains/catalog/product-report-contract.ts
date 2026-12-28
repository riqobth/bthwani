import {ServiceError} from '../../service-error';
import {isTimestamp,record,storeId,trimmedText} from '../../validation/primitives';

export type ProductReportSnapshot={offerId:number;storeId:number;productId:number;variantId:number;productRevision:number;offerRevision:number;scopeStoreId:number|null;title:string;label:string;unit:string};
export type ProductReportDecision='confirmed'|'no_change';
export type ProductReportReview={caseId:number;actorId:number;version:string;decision:ProductReportDecision;reason:string;current:ProductReportSnapshot|null;createdAt:string};
export type ProductReportEntry={caseId:number;report:ProductReportSnapshot;body:string;createdAt:string;current:ProductReportSnapshot|null;version:string;review:ProductReportReview|null};
export type ProductReportPage={items:ProductReportEntry[];more:boolean};
export function validReportVersion(v:unknown):v is string{return typeof v==='string'&&/^[a-f0-9]{64}$/.test(v)}
export function parseProductReportSnapshot(v:unknown):ProductReportSnapshot{
 if(!record(v)||Object.keys(v).length!==10||!storeId(v.offerId)||!storeId(v.storeId)||!storeId(v.productId)||
  !storeId(v.variantId)||(v.scopeStoreId!==null&&v.scopeStoreId!==v.storeId)||!storeId(v.productRevision)||!storeId(v.offerRevision))throw new ServiceError(503);
 return {offerId:v.offerId,storeId:v.storeId,productId:v.productId,variantId:v.variantId,
  productRevision:v.productRevision,offerRevision:v.offerRevision,scopeStoreId:v.scopeStoreId,title:trimmedText(v.title,120,503),
  label:trimmedText(v.label,120,503),unit:trimmedText(v.unit,40,503)};
}
function current(v:unknown){return v===null?null:parseProductReportSnapshot(v)}
export function parseProductReportReview(v:unknown):ProductReportReview{
 if(!record(v)||Object.keys(v).length!==7||!storeId(v.caseId)||!storeId(v.actorId)||!validReportVersion(v.version)||
  (v.decision!=='confirmed'&&v.decision!=='no_change')||!isTimestamp(v.createdAt))throw new ServiceError(503);
 return {caseId:v.caseId,actorId:v.actorId,version:v.version,decision:v.decision,reason:trimmedText(v.reason,1000,503),
  current:current(v.current),createdAt:v.createdAt};
}
export function parseProductReportPage(v:unknown,before?:number):ProductReportPage{
 if(!record(v)||Object.keys(v).length!==2||!Array.isArray(v.items)||v.items.length>50||typeof v.more!=='boolean'||
  v.more&&v.items.length!==50)throw new ServiceError(503);
 let cursor=before??Infinity;
 const items=v.items.map((e):ProductReportEntry=>{
  if(!record(e)||Object.keys(e).length!==7||!storeId(e.caseId)||e.caseId>=cursor||!validReportVersion(e.version)||
   !isTimestamp(e.createdAt))throw new ServiceError(503);
  cursor=e.caseId;
  const report=parseProductReportSnapshot(e.report),now=current(e.current);
  const review=e.review===null?null:parseProductReportReview(e.review);
  if(review&&review.caseId!==e.caseId||now&&now.offerId!==report.offerId)throw new ServiceError(503);
  return {caseId:e.caseId,report,body:trimmedText(e.body,1000,503),createdAt:e.createdAt,current:now,version:e.version,review};
 });
 return {items,more:v.more};
}

export function parseProductReportPreparation(v:unknown){
 if(!record(v)||Object.keys(v).length!==2||!validReportVersion(v.version))throw new ServiceError(503);
 return {report:parseProductReportSnapshot(v.report),version:v.version};
}
