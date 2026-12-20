import type {ClientContext} from '../client-context';
import type {Session} from '../contracts';
import {ServiceError} from '../service-error';
import {record,storeId,trimmedText} from '../validation/primitives';

export type CustomerStoreReview={orderId:number;state:'none'|'pending'|'published'|'rejected';body:string|null};
export type OperatorStoreReview={id:number;orderId:number;storeId:number;score:number;body:string;state:'pending'|'published'|'rejected';createdAt:string};
export type PublicStoreReview={id:number;score:number;body:string;publishedAt:string};
type Page<T>={items:T[];more:boolean};
function date(v:unknown):v is string{return typeof v==='string'&&Number.isFinite(Date.parse(v))}
function score(v:unknown):v is number{return typeof v==='number'&&Number.isInteger(v)&&v>=1&&v<=5}
function customer(v:unknown,id:number):CustomerStoreReview{
 if(!record(v)||Object.keys(v).length!==3||v.orderId!==id||
  typeof v.state!=='string'||!['none','pending','published','rejected'].includes(v.state))throw new ServiceError(503);
 if(v.state==='none'?v.body!==null:typeof v.body!=='string')throw new ServiceError(503);
 return {orderId:id,state:v.state as CustomerStoreReview['state'],body:v.body===null?null:trimmedText(v.body,500,503)};
}
function operator(v:unknown):OperatorStoreReview{
 if(!record(v)||Object.keys(v).length!==7||!storeId(v.id)||!storeId(v.orderId)||!storeId(v.storeId)||!score(v.score)||
  typeof v.state!=='string'||!['pending','published','rejected'].includes(v.state)||!date(v.createdAt))throw new ServiceError(503);
 return {id:v.id,orderId:v.orderId,storeId:v.storeId,score:v.score,body:trimmedText(v.body,500,503),
  state:v.state as OperatorStoreReview['state'],createdAt:v.createdAt};
}
function published(v:unknown):PublicStoreReview{
 if(!record(v)||Object.keys(v).length!==4||!storeId(v.id)||!score(v.score)||!date(v.publishedAt))throw new ServiceError(503);
 return {id:v.id,score:v.score,body:trimmedText(v.body,500,503),publishedAt:v.publishedAt};
}
function page<T extends {id:number}>(v:unknown,parse:(v:unknown)=>T,before?:number):Page<T>{
 if(!record(v)||Object.keys(v).length!==2||!Array.isArray(v.items)||v.items.length>20||typeof v.more!=='boolean'||
  (v.more&&v.items.length!==20))throw new ServiceError(503);
 const items=v.items.map(parse);
 if(items.some((x,i)=>(before!==undefined&&x.id>=before)||(i>0&&items[i-1]!==undefined&&items[i-1]!.id<=x.id)))throw new ServiceError(503);
 return {items,more:v.more};
}
export function storeReviewOperations({api,writeHeaders,bounded}:ClientContext){
 function ids(id?:number,before?:number){if((id!==undefined&&!storeId(id))||(before!==undefined&&!storeId(before)))throw new ServiceError(400)}
 return {
  customerStoreReview:(s:Session,id:number,body?:string)=>bounded(async(signal)=>{
   ids(id);if(body!==undefined)trimmedText(body,500,400);
   const opts={signal,headers:writeHeaders(s),params:{path:{id}}};
   const r=body===undefined?await api.GET('/me/store-reviews/{id}',opts):await api.POST('/me/store-reviews/{id}',{...opts,body:{body}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=customer(r.data,id);if(body!==undefined&&v.body!==body)throw new ServiceError(503);return v;
  }),
  operatorStoreReviews:(s:Session,before?:number)=>bounded(async(signal)=>{
   ids(undefined,before);const r=await api.GET('/operator/store-reviews',{signal,headers:writeHeaders(s),params:{query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const p=page(r.data,operator,before);if(p.items.some(v=>v.state!=='pending'))throw new ServiceError(503);return p;
  }),
  decideStoreReview:(s:Session,id:number,decision:'published'|'rejected',note:string)=>bounded(async(signal)=>{
   ids(id);trimmedText(note,500,400);
   const r=await api.POST('/operator/store-reviews/{id}/decision',{signal,headers:writeHeaders(s),params:{path:{id}},body:{decision,note}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=operator(r.data);if(v.id!==id||v.state!==decision)throw new ServiceError(503);return v;
  }),
  publicStoreReviews:(id:number,before?:number)=>bounded(async(signal)=>{
   ids(id,before);const r=await api.GET('/public/stores/{id}/reviews',{signal,params:{path:{id},query:before===undefined?{}:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return page(r.data,published,before);
  })
 };
}
