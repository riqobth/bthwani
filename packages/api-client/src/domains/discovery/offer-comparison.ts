import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {nonnegativeMinor,record,storeId,trimmedText,validCurrencyCode} from '../../validation/primitives';

export type OfferComparison=components['schemas']['PublicOfferComparison'];

export function parseOfferComparison(value:unknown,store:number,item:number):OfferComparison {
 if(!record(value)||value.storeId!==store||value.itemId!==item||!storeId(store)||!storeId(item)||
  !nonnegativeMinor(value.priceMinor)||!validCurrencyCode(value.currency)||!record(value.attributes)||Array.isArray(value.attributes)||
  (value.measurement!==undefined&&(typeof value.measurement!=='string'||!['mass','volume','length'].includes(value.measurement))))throw new ServiceError(503);
 const attributes:OfferComparison['attributes']={};
 for(const [key,entry] of Object.entries(value.attributes)){
  if(!key||trimmedText(key,120,503)!==key||!['string','number','boolean'].includes(typeof entry)||
    (typeof entry==='number'&&!Number.isFinite(entry)))throw new ServiceError(503);
  Object.defineProperty(attributes,key,{value:entry,enumerable:true,configurable:true,writable:true});
 }
 if(Object.keys(value).length!==7+Number(value.measurement!==undefined))throw new ServiceError(503);
 return {storeId:store,itemId:item,title:trimmedText(value.title,120,503),unit:trimmedText(value.unit,40,503),
  priceMinor:value.priceMinor,currency:value.currency,attributes,
  ...(value.measurement!==undefined?{measurement:value.measurement as OfferComparison['measurement']}: {})};
}
