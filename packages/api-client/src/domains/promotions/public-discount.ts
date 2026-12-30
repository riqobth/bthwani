import {validQuantityOffer,validQuantityAllocations} from './quantity-validation';
import type {Session} from '../identity/contracts';
import type {components} from '../../generated/api.generated';
import type {ClientContext} from '../../client-context';
import {ServiceError} from '../../service-error';
import {storeId} from '../../validation/primitives';

export type PublicDiscount=components['schemas']['PublicDiscount'];
export type PublicDiscountQuote={discount:PublicDiscount|null;finalSubtotalMinor:number};

export function parsePublicDiscountQuote(value:unknown,subtotal:number):PublicDiscountQuote {
 if(typeof value!=='object'||value===null||!('discount' in value)||!('finalSubtotalMinor' in value))throw new ServiceError(503);
 const {discount,finalSubtotalMinor}=value;
 if(typeof finalSubtotalMinor!=='number'||!Number.isSafeInteger(finalSubtotalMinor)||finalSubtotalMinor<0||finalSubtotalMinor>subtotal)throw new ServiceError(503);
 if(discount===null){if(finalSubtotalMinor!==subtotal)throw new ServiceError(503);return {discount,finalSubtotalMinor}}
 if(typeof discount!=='object'||!discount||!('campaignId' in discount)||!storeId(discount.campaignId)||
  !('code' in discount)||typeof discount.code!=='string'||!/^[A-Z0-9_-]{3,32}$/.test(discount.code)||
  !('title' in discount)||typeof discount.title!=='string'||!discount.title.length||discount.title.length>80||
  !('fundingSource' in discount)||(discount.fundingSource!=='merchant'&&discount.fundingSource!=='platform')||
  ('firstOrderOnly' in discount&&typeof discount.firstOrderOnly!=='boolean')||
  !('discountMinor' in discount)||typeof discount.discountMinor!=='number'||discount.discountMinor<=0||
  discount.discountMinor!==subtotal-finalSubtotalMinor||
  !('finalSubtotalMinor' in discount)||discount.finalSubtotalMinor!==finalSubtotalMinor)throw new ServiceError(503);
 if(('quantityFingerprint' in discount)||('quantityAllocations' in discount)||('quantityOffer' in discount)){
  if(!('quantityFingerprint' in discount)||typeof discount.quantityFingerprint!=='string'||!/^[a-f0-9]{64}$/.test(discount.quantityFingerprint)||
   !('quantityOffer' in discount)||!validQuantityOffer(discount.quantityOffer)||!('quantityAllocations' in discount)||
   !validQuantityAllocations(discount.quantityAllocations)||
   discount.quantityAllocations.reduce((sum,a)=>sum+BigInt(a.discountMinor),0n)!==BigInt(discount.discountMinor))throw new ServiceError(503);
 }
 return {discount:discount as PublicDiscount,finalSubtotalMinor};
}

export function publicDiscountOperations({api,bounded,headers}:ClientContext){
 return {
  publicStoreDiscountQuote:(id:number,subtotalMinor:number,currency:string,session?:Session,items?:{itemId:number;quantity:number}[],handoverMethod?:'pickup'|'delivery')=>bounded(async signal=>{
   if((handoverMethod!==undefined&&(!items?.length||!['pickup','delivery'].includes(handoverMethod)))||!storeId(id)||!Number.isSafeInteger(subtotalMinor)||subtotalMinor<0||!/^[A-Z]{3}$/.test(currency))throw new ServiceError(400);
   const options={signal,params:{path:{id}},body:{subtotalMinor,currency,...(items?.length?{items}:{}),...(handoverMethod?{handoverMethod}:{})}};
   const r=session?await api.POST('/me/stores/{id}/discount-quote',{...options,headers:headers(session)}):
    await api.POST('/public/stores/{id}/discount-quote',options);
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parsePublicDiscountQuote(r.data,subtotalMinor);
  }),
 };
}
