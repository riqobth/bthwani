import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {record,storeId,trimmedText} from '../../validation/primitives';

export type ReviewPhoto={reviewId:number;revision:string;textRevision:string;candidate:boolean;published:boolean;canApprove:boolean};
type PhotoCommand={requestId:string;revision:string;textRevision:string};
export type CustomerReviewPhotoCommand=PhotoCommand&({action:'upload';base64:string}|{action:'discard'|'remove'});
export type OperatorReviewPhotoCommand=PhotoCommand&{action:'approve'|'reject'|'remove';note:string};
export type CustomerProductReviewPhotoCommand=PhotoCommand&({action:'upload';base64:string;consent:true}|{action:'discard'|'remove'});
export type ReviewPhotoTakedownItem={cursor:number;reviewId:number;kind:'store'|'product';title:string;revision:string;textRevision:string};
export type ProductReviewPhotoQueueItem={reviewId:number;productId:number;title:string;score:number;revision:string;textRevision:string};
export type ReviewPhotoCommand=CustomerReviewPhotoCommand|OperatorReviewPhotoCommand;
export type ReviewPhotoQueueItem={reviewId:number;storeId:number;body:string;revision:string;textRevision:string};
function rev(v:unknown,zero=false):v is string{
 return typeof v==='string'&&/^(0|[1-9][0-9]{0,18})$/.test(v)&&(zero||v!=='0')&&BigInt(v)<9223372036854775807n;
}
function photo(v:unknown):ReviewPhoto{
 if(!record(v)||Object.keys(v).length!==6||!storeId(v.reviewId)||!rev(v.revision,true)||!rev(v.textRevision)||
  typeof v.candidate!=='boolean'||typeof v.published!=='boolean'||typeof v.canApprove!=='boolean'||v.canApprove&&!v.candidate)throw new ServiceError(503);
 return {reviewId:v.reviewId,revision:v.revision,textRevision:v.textRevision,candidate:v.candidate,published:v.published,canApprove:v.canApprove};
}
function image(v:unknown):string{
 if(!record(v)||Object.keys(v).length!==2||typeof v.digest!=='string'||!(/^[0-9a-f]{64}$/).test(v.digest)||
  typeof v.base64!=='string'||v.base64.length>2796204||!/^\/9j\//.test(v.base64))throw new ServiceError(503);
 return v.base64;
}
export function reviewPhotoOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  reviewPhotoTakedowns:(s:Session,before?:number)=>bounded(async signal=>{
   if(before!==undefined&&!storeId(before))throw new ServiceError(400);
   const r=await api.GET('/operator/review-photo-takedowns',{signal,cache:'no-store',headers:headers(s),params:{query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=r.data;
   if(!record(v)||!Array.isArray(v.items)||v.items.length>20||typeof v.more!=='boolean'||v.more&&v.items.length!==20)throw new ServiceError(503);
   const items=v.items.map((p:unknown):ReviewPhotoTakedownItem=>{
    if(!record(p)||!storeId(p.cursor)||!storeId(p.reviewId)||(p.kind!=='store'&&p.kind!=='product')||!rev(p.revision)||!rev(p.textRevision))throw new ServiceError(503);
    return {cursor:p.cursor,reviewId:p.reviewId,kind:p.kind,title:trimmedText(p.title,120,503),revision:p.revision,textRevision:p.textRevision};
   });
   if(items.some((p,i)=>before!==undefined&&p.cursor>=before||(items[i-1]?.cursor??Infinity)<=p.cursor))throw new ServiceError(503);
   return {items,more:v.more};
  }),
  customerProductReviewPhoto:(s:Session,id:number,productId:number,input?:CustomerProductReviewPhotoCommand)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(productId))throw new ServiceError(400);
   const path={id,productId};
   const r=input?await api.PUT('/me/orders/{id}/products/{productId}/review-photo',{signal,headers:writeHeaders(s),params:{path},body:input}):
    await api.GET('/me/orders/{id}/products/{productId}/review-photo',{signal,cache:'no-store',headers:headers(s),params:{path}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return photo(r.data);
  }),
  operatorProductReviewPhoto:(s:Session,id:number,input?:OperatorReviewPhotoCommand)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=input?await api.PUT('/operator/product-review-photos/{id}',{signal,headers:writeHeaders(s),params:{path:{id}},body:input}):
    await api.GET('/operator/product-review-photos/{id}',{signal,cache:'no-store',headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);const v=photo(r.data);
   if(v.reviewId!==id)throw new ServiceError(503);return v;
  }),
  productReviewPhotoQueue:(s:Session,before?:number)=>bounded(async signal=>{
   if(before!==undefined&&!storeId(before))throw new ServiceError(400);
   const r=await api.GET('/operator/product-review-photos',{signal,cache:'no-store',headers:headers(s),params:{query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=r.data;
   if(!record(v)||!Array.isArray(v.items)||v.items.length>20||typeof v.more!=='boolean'||v.more&&v.items.length!==20)throw new ServiceError(503);
   const items=v.items.map((p:unknown):ProductReviewPhotoQueueItem=>{
    if(!record(p)||!storeId(p.reviewId)||!storeId(p.productId)||!Number.isInteger(p.score)||Number(p.score)<1||Number(p.score)>5||
     !rev(p.revision)||!rev(p.textRevision))throw new ServiceError(503);
    return {reviewId:p.reviewId,productId:p.productId,title:trimmedText(p.title,120,503),score:Number(p.score),revision:p.revision,textRevision:p.textRevision};
   });
   if(items.some((p,i)=>before!==undefined&&p.reviewId>=before||(items[i-1]?.reviewId??Infinity)<=p.reviewId))throw new ServiceError(503);
   return {items,more:v.more};
  }),
  customerProductReviewPhotoImage:(s:Session,id:number,productId:number,kind:'candidate'|'published')=>bounded(async signal=>{
   if(!storeId(id)||!storeId(productId))throw new ServiceError(400);
   const r=await api.GET('/me/orders/{id}/products/{productId}/review-photo/image/{kind}',{signal,cache:'no-store',headers:headers(s),params:{path:{id,productId,kind}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return image(r.data);
  }),
  operatorProductReviewPhotoImage:(s:Session,id:number,revision:string,kind:'candidate'|'published'='candidate')=>bounded(async signal=>{
   if(!storeId(id)||!rev(revision))throw new ServiceError(400);
   const r=await api.GET('/operator/product-review-photos/{id}/image/{kind}',{signal,cache:'no-store',headers:headers(s),params:{path:{id,kind},query:{revision}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return image(r.data);
  }),
  publicProductReviewPhotos:(id:number,before?:number)=>bounded(async signal=>{
   if(!storeId(id)||before!==undefined&&!storeId(before))throw new ServiceError(400);
   const r=await api.GET('/public/offers/{id}/review-photos',{signal,cache:'no-store',params:{path:{id},query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=r.data;
   if(!record(v)||!Array.isArray(v.items)||v.items.length>20||typeof v.more!=='boolean'||v.more&&v.items.length!==20)throw new ServiceError(503);
   const items=v.items.map((p:unknown)=>{
    if(!record(p)||!storeId(p.reviewId)||!Number.isInteger(p.score)||Number(p.score)<1||Number(p.score)>5)throw new ServiceError(503);
    return {reviewId:p.reviewId,score:Number(p.score)};
   });
   if(items.some((p,i)=>before!==undefined&&p.reviewId>=before||(items[i-1]?.reviewId??Infinity)<=p.reviewId))throw new ServiceError(503);
   return {items,more:v.more};
  }),
  publicProductReviewPhotoImage:(id:number,photoId:number)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(photoId))throw new ServiceError(400);
   const r=await api.GET('/public/offers/{id}/review-photos/{photoId}',{signal,cache:'no-store',params:{path:{id,photoId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return image(r.data);
  }),
  customerReviewPhoto:(s:Session,id:number,input?:CustomerReviewPhotoCommand)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=input?await api.PUT('/me/order-review-photos/{id}',{signal,headers:writeHeaders(s),params:{path:{id}},body:input}):
    await api.GET('/me/order-review-photos/{id}',{signal,cache:'no-store',headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return photo(r.data);
  }),
  operatorReviewPhoto:(s:Session,id:number,input?:OperatorReviewPhotoCommand)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=input?await api.PUT('/operator/store-review-photos/{id}',{signal,headers:writeHeaders(s),params:{path:{id}},body:input}):
    await api.GET('/operator/store-review-photos/{id}',{signal,cache:'no-store',headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);const v=photo(r.data);
   if(v.reviewId!==id)throw new ServiceError(503);return v;
  }),
  reviewPhotoQueue:(s:Session,before?:number)=>bounded(async signal=>{
   if(before!==undefined&&!storeId(before))throw new ServiceError(400);
   const r=await api.GET('/operator/store-review-photos',{signal,cache:'no-store',headers:headers(s),params:{query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=r.data;
   if(!record(v)||!Array.isArray(v.items)||v.items.length>20||typeof v.more!=='boolean'||v.more&&v.items.length!==20)throw new ServiceError(503);
   const items=v.items.map((p:unknown):ReviewPhotoQueueItem=>{
    if(!record(p)||!storeId(p.reviewId)||!storeId(p.storeId)||!rev(p.revision)||!rev(p.textRevision))throw new ServiceError(503);
    return {reviewId:p.reviewId,storeId:p.storeId,revision:p.revision,textRevision:p.textRevision,body:trimmedText(p.body,500,503)};
   });
   if(items.some((p,i)=>{const previous=items[i-1];return before!==undefined&&p.reviewId>=before||!!previous&&previous.reviewId<=p.reviewId}))throw new ServiceError(503);
   return {items,more:v.more};
  }),
  reviewPhotoImage:(s:Session|undefined,mode:'customer'|'operator'|'public',id:number,kind:'candidate'|'published',revision?:string)=>bounded(async signal=>{
   if(!storeId(id)||mode!=='public'&&!s||mode==='public'&&kind!=='published')throw new ServiceError(400);
   if(mode==='public'){
    const r=await api.GET('/public/store-review-photos/{id}',{signal,cache:'no-store',params:{path:{id}}});
    if(!r.response.ok)throw new ServiceError(r.response.status);return image(r.data);
   }
   if(!s)throw new ServiceError(400);
   if(mode==='operator'&&!rev(revision))throw new ServiceError(400);
   const r=mode==='customer'?await api.GET('/me/order-review-photos/{id}/image/{kind}',{signal,cache:'no-store',headers:headers(s),params:{path:{id,kind}}}):
    await api.GET('/operator/store-review-photos/{id}/image/{kind}',{signal,cache:'no-store',headers:headers(s),params:{path:{id,kind},query:{revision:revision!}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return image(r.data);
  }),
 };
}
