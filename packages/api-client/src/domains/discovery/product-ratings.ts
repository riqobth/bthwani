import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {record,storeId,trimmedText} from '../../validation/primitives';

export type ProductRatingItem={productId:number;title:string;score:number|null;revision:string|null};
export type OrderProductRatings={orderId:number;items:ProductRatingItem[]};
function revision(v:unknown):v is string{
 return typeof v==='string'&&/^[1-9][0-9]{0,18}$/.test(v)&&BigInt(v)<9223372036854775807n;
}
function score(v:unknown):v is number{return typeof v==='number'&&Number.isInteger(v)&&v>=1&&v<=5}
export function parseOrderProductRatings(v:unknown,id:number):OrderProductRatings{
 if(!record(v)||Object.keys(v).length!==2||v.orderId!==id||!Array.isArray(v.items)||v.items.length>50)throw new ServiceError(503);
 const items=v.items.map((item:unknown):ProductRatingItem=>{
  if(!record(item)||Object.keys(item).length!==4||!storeId(item.productId)||
   !(item.score===null&&item.revision===null||score(item.score)&&revision(item.revision)))throw new ServiceError(503);
  return {productId:item.productId,title:trimmedText(item.title,120,503),score:item.score as number|null,revision:item.revision as string|null};
 });
 if(items.some((item,i)=>i>0&&(items[i-1]?.productId??0)>=item.productId))throw new ServiceError(503);
 return {orderId:id,items};
}
export function productRatingOperations({api,writeHeaders,bounded}:ClientContext){
 return {
  orderProductRatings:(s:Session,id:number,input?:{productId:number;score:number;revision?:string})=>bounded(async(signal)=>{
   if(!storeId(id)||input&&(!storeId(input.productId)||!score(input.score)||input.revision!==undefined&&!revision(input.revision)))throw new ServiceError(400);
   const params={path:{id}},headers=writeHeaders(s);
   const r=input?await api.PUT('/me/order-product-ratings/{id}',{signal,headers,params,body:input}):
    await api.GET('/me/order-product-ratings/{id}',{signal,headers,params});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const value=parseOrderProductRatings(r.data,id);
   if(input&&!value.items.some(item=>item.productId===input.productId&&item.score===input.score&&item.revision!==null))throw new ServiceError(503);
   return value;
  }),
  offerProductRating:(id:number)=>bounded(async(signal)=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/public/offers/{id}/product-rating',{signal,cache:'no-store',params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const v=r.data;
   if(!record(v)||Object.keys(v).length!==4||v.offerId!==id||!storeId(v.productId)||
    !Number.isSafeInteger(v.count)||v.count<0||!Number.isSafeInteger(v.total)||v.total<v.count||v.total>5*v.count)
    throw new ServiceError(503);
   return v;
  }),
 };
}
