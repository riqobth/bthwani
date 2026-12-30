import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {isTimestamp as date,record,storeId,trimmedText} from '../../validation/primitives';

export type CustomerStoreReview={orderId:number;state:'none'|'pending'|'published'|'rejected'|'withdrawn'|'removed';body:string|null;revision:string|null};
export type OperatorStoreReview={id:number;orderId:number;storeId:number;score:number;body:string;state:'pending'|'published'|'rejected'|'withdrawn'|'removed';createdAt:string;revision:string;report?:string|null};
type ReviewContent={id:number;score:number;body:string;publishedAt:string;reply:string|null};
export type PublicStoreReview=ReviewContent&{hasPhoto:boolean};
export type MerchantStoreReview=ReviewContent&{revision:string;reported:boolean};
export type OperatorStoreReviewReport={id:number;reviewId:number;storeId:number;score:number;body:string;report:string;createdAt:string;resolution:string|null;resolvedAt:string|null};
type Page<T>={items:T[];more:boolean};
function report(v:unknown):OperatorStoreReviewReport{
 if(!record(v)||Object.keys(v).length!==9||!storeId(v.id)||!storeId(v.reviewId)||!storeId(v.storeId)||!score(v.score)||!date(v.createdAt)||
  !((v.resolution===null&&v.resolvedAt===null)||(typeof v.resolution==='string'&&date(v.resolvedAt))))throw new ServiceError(503);
 return {id:v.id,reviewId:v.reviewId,storeId:v.storeId,score:v.score,body:trimmedText(v.body,500,503),report:trimmedText(v.report,500,503),createdAt:v.createdAt,
  resolution:v.resolution===null?null:trimmedText(v.resolution,500,503),resolvedAt:v.resolvedAt as string|null};
}
function score(v:unknown):v is number{return typeof v==='number'&&Number.isInteger(v)&&v>=1&&v<=5}
function revision(v:unknown):v is string{return typeof v==='string'&&/^[1-9][0-9]{0,18}$/.test(v)&&BigInt(v)<9223372036854775807n}
function customer(v:unknown,id:number):CustomerStoreReview{
 if(!record(v)||Object.keys(v).length!==4||v.orderId!==id||
  typeof v.state!=='string'||!['none','pending','published','rejected','withdrawn','removed'].includes(v.state))throw new ServiceError(503);
 if(v.state==='none'?v.body!==null||v.revision!==null:typeof v.body!=='string'||!revision(v.revision))throw new ServiceError(503);
 return {orderId:id,state:v.state as CustomerStoreReview['state'],body:v.body===null?null:trimmedText(v.body,500,503),revision:v.revision as string|null};
}
function operator(v:unknown):OperatorStoreReview{
 if(!record(v)||![8,9].includes(Object.keys(v).length)||('report' in v&&v.report!==null&&typeof v.report!=='string')||!revision(v.revision)||!storeId(v.id)||!storeId(v.orderId)||!storeId(v.storeId)||!score(v.score)||
  typeof v.state!=='string'||!['pending','published','rejected','withdrawn','removed'].includes(v.state)||!date(v.createdAt))throw new ServiceError(503);
 return {id:v.id,orderId:v.orderId,storeId:v.storeId,score:v.score,body:trimmedText(v.body,500,503),
  state:v.state as OperatorStoreReview['state'],createdAt:v.createdAt,revision:v.revision,
  ...('report' in v?{report:v.report===null?null:trimmedText(v.report,500,503)}:{})};
}
function content(v:unknown):ReviewContent{
 if(!record(v)||Object.keys(v).length!==5||!storeId(v.id)||!score(v.score)||!date(v.publishedAt))throw new ServiceError(503);
 return {id:v.id,score:v.score,body:trimmedText(v.body,500,503),publishedAt:v.publishedAt,reply:v.reply===null?null:trimmedText(v.reply,500,503)};
}
function published(v:unknown):PublicStoreReview{
 if(!record(v)||Object.keys(v).length!==6||typeof v.hasPhoto!=='boolean')throw new ServiceError(503);
 const {hasPhoto,...rest}=v;return {...content(rest),hasPhoto};
}
function merchant(v:unknown):MerchantStoreReview{
 if(!record(v)||Object.keys(v).length!==7||!revision(v.revision)||typeof v.reported!=='boolean')throw new ServiceError(503);
 const {revision:rev,reported,...rest}=v;
 return {...content(rest),revision:rev,reported};
}
function page<T extends {id:number}>(v:unknown,parse:(v:unknown)=>T,before?:number):Page<T>{
 if(!record(v)||Object.keys(v).length!==2||!Array.isArray(v.items)||v.items.length>20||typeof v.more!=='boolean'||
  (v.more&&v.items.length!==20))throw new ServiceError(503);
 const items=v.items.map(parse);
 if(items.some((x,i)=>{const prev=items[i-1];return (before!==undefined&&x.id>=before)||(prev!==undefined&&prev.id<=x.id);}))throw new ServiceError(503);
 return {items,more:v.more};
}
export function storeReviewOperations({api,writeHeaders,bounded}:ClientContext){
 function ids(id?:number,before?:number){if((id!==undefined&&!storeId(id))||(before!==undefined&&!storeId(before)))throw new ServiceError(400)}
 return {
  operatorStoreReviewReports:(s:Session,before?:number)=>bounded(async(signal)=>{
   ids(undefined,before);const r=await api.GET('/operator/store-reviews/reports',{signal,headers:writeHeaders(s),params:{query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return page(r.data,report,before);
  }),
  resolveOperatorStoreReviewReport:(s:Session,id:number,note:string)=>bounded(async(signal)=>{
   ids(id);trimmedText(note,500,400);
   const r=await api.POST('/operator/store-review-reports/{id}/resolve',{signal,headers:writeHeaders(s),params:{path:{id}},body:{note}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=r.data;if(!record(v)||Object.keys(v).length!==3||v.id!==id||v.resolution!==note||!date(v.resolvedAt))throw new ServiceError(503);
   return {id,resolution:note,resolvedAt:v.resolvedAt};
  }),
  withdrawCustomerStoreReview:(s:Session,id:number,expected:string)=>bounded(async(signal)=>{
   ids(id);if(!revision(expected))throw new ServiceError(400);
   const r=await api.POST('/me/store-reviews/{id}/withdraw',{signal,headers:writeHeaders(s),params:{path:{id}},body:{revision:expected}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=customer(r.data,id);if(v.state!=='withdrawn')throw new ServiceError(503);return v;
  }),
  removeOperatorStoreReview:(s:Session,id:number,expected:string,note:string)=>bounded(async(signal)=>{
   ids(id);if(!revision(expected))throw new ServiceError(400);trimmedText(note,500,400);
   const r=await api.POST('/operator/store-reviews/{id}/remove',{signal,headers:writeHeaders(s),params:{path:{id}},body:{revision:expected,note}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=operator(r.data);if(v.id!==id||!['removed','pending','rejected'].includes(v.state)||v.revision!==(BigInt(expected)+1n).toString())throw new ServiceError(503);return v;
  }),
  merchantStoreReviews:(s:Session,id:number,before?:number)=>bounded(async(signal)=>{
   ids(id,before);const r=await api.GET('/merchant/stores/{id}/reviews',{signal,headers:writeHeaders(s),params:{path:{id},query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return page(r.data,merchant,before);
  }),
  respondMerchantStoreReview:(s:Session,store:number,id:number,expected:string,body:string,action:'reply'|'report')=>bounded(async(signal)=>{
   ids(store,id);if(!revision(expected))throw new ServiceError(400);trimmedText(body,500,400);
   const opts={signal,headers:writeHeaders(s),params:{path:{id:store,reviewId:id}},body:{body,revision:expected}};
   const r=action==='reply'?await api.POST('/merchant/stores/{id}/reviews/{reviewId}/reply',opts):
    await api.POST('/merchant/stores/{id}/reviews/{reviewId}/report',opts);
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=merchant(r.data);if(v.id!==id||(action==='reply'?v.reply!==body:!v.reported))throw new ServiceError(503);return v;
  }),
  customerStoreReview:(s:Session,id:number,body?:string)=>bounded(async(signal)=>{
   ids(id);if(body!==undefined)trimmedText(body,500,400);
   const opts={signal,headers:writeHeaders(s),params:{path:{id}}};
   const r=body===undefined?await api.GET('/me/store-reviews/{id}',opts):await api.POST('/me/store-reviews/{id}',{...opts,body:{body}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=customer(r.data,id);if(body!==undefined&&v.body!==body)throw new ServiceError(503);return v;
  }),
  editCustomerStoreReview:(s:Session,id:number,body:string,expected:string)=>bounded(async(signal)=>{
   ids(id);trimmedText(body,500,400);if(!revision(expected))throw new ServiceError(400);
   const r=await api.PUT('/me/store-reviews/{id}',{signal,headers:writeHeaders(s),params:{path:{id}},body:{body,revision:expected}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=customer(r.data,id);if(v.body!==body)throw new ServiceError(503);return v;
  }),
  operatorStoreReviews:(s:Session,before?:number)=>bounded(async(signal)=>{
   ids(undefined,before);const r=await api.GET('/operator/store-reviews',{signal,headers:writeHeaders(s),params:{query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=page(r.data,operator,before);if(p.items.some(v=>v.state!=='pending'))throw new ServiceError(503);return p;
  }),
  publishedOperatorStoreReviews:(s:Session,before?:number)=>bounded(async(signal)=>{
   ids(undefined,before);const r=await api.GET('/operator/store-reviews/published',{signal,headers:writeHeaders(s),params:{query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=page(r.data,operator,before);if(p.items.some(v=>v.state!=='published'))throw new ServiceError(503);return p;
  }),
  decideStoreReview:(s:Session,id:number,decision:'published'|'rejected',note:string,expected:string)=>bounded(async(signal)=>{
   ids(id);trimmedText(note,500,400);if(!revision(expected))throw new ServiceError(400);
   const r=await api.POST('/operator/store-reviews/{id}/decision',{signal,headers:writeHeaders(s),params:{path:{id}},body:{decision,note,revision:expected}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=operator(r.data);if(v.id!==id||v.state!==decision||v.revision!==(BigInt(expected)+1n).toString())throw new ServiceError(503);return v;
  }),
  publicStoreReviews:(id:number,before?:number)=>bounded(async(signal)=>{
   ids(id,before);const r=await api.GET('/public/stores/{id}/reviews',{signal,params:{path:{id},query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return page(r.data,published,before);
  })
 };
}
