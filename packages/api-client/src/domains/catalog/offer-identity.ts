import {ServiceError} from '../../service-error';
import {record,storeId,trimmedText} from '../../validation/primitives';

export type CatalogOfferIdentity={productId:number;variantId:number;title:string;label:string;unit:string};

export function parseCatalogOfferIdentity(value:unknown):CatalogOfferIdentity{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==5||!storeId(value.productId)||!storeId(value.variantId))
  throw new ServiceError(503);
 return {productId:value.productId,variantId:value.variantId,title:trimmedText(value.title,120,503),
  label:trimmedText(value.label,120,503),unit:trimmedText(value.unit,40,503)};
}

export function sameCatalogOfferIdentity(a:CatalogOfferIdentity,b:CatalogOfferIdentity){
 return a.productId===b.productId&&a.variantId===b.variantId&&a.title===b.title&&a.label===b.label&&a.unit===b.unit;
}
