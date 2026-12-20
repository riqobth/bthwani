import type {ClientContext} from '../client-context';
import type {Session,OperatorLegacyCatalogueItem,SharedCatalogueReviewInput,SharedCatalogueReviewMatch,SharedCatalogueVariant,SharedCatalogueStore,SharedCatalogueProductInput,SharedCatalogueAddVariantInput,SharedCatalogueUpdateInput,SharedCatalogueVariantUpdateInput,SharedCatalogueOfferInput,SharedCatalogueOfferReceipt} from '../contracts';
import {ServiceError} from '../service-error';
import {isNonNilUuid,record,storeId} from '../validation/primitives';
import {normalizeGTIN} from './gtin';
import {parseCatalogItem} from '../validation/catalog';

function revision(v:unknown):v is string{return typeof v==='string'&&/^[1-9][0-9]{0,17}$/.test(v)}
function variant(v:unknown):SharedCatalogueVariant{
 if(!record(v)||!storeId(v.productId)||!storeId(v.variantId)||typeof v.title!=='string'||!v.title||
  typeof v.brand!=='string'||typeof v.label!=='string'||!v.label||!revision(v.revision)||
  typeof v.gtin!=='string'||(v.gtin!==''&&normalizeGTIN(v.gtin)!==v.gtin)||!record(v.attributes)||
  Object.values(v.attributes).some(x=>!['string','number','boolean'].includes(typeof x)))throw new ServiceError(503);
 return v as SharedCatalogueVariant;
}
function page(v:unknown){
 if(!Array.isArray(v)||v.length>50)throw new ServiceError(503);
 const rows=v.map(variant);
 if(rows.some((r,i)=>i>0&&r.variantId<=rows[i-1]!.variantId))throw new ServiceError(503);
 return rows;
}
export function validSharedCatalogueOffer(v:SharedCatalogueOfferInput){
 return !!v&&isNonNilUuid(v.requestId)&&storeId(v.variantId)&&typeof v.unit==='string'&&v.unit.trim()===v.unit&&v.unit.length>0&&Array.from(v.unit).length<=40&&
  Number.isSafeInteger(v.priceMinor)&&v.priceMinor>=0&&/^[A-Z]{3}$/.test(v.currency)&&
  Number.isInteger(v.stockQty)&&v.stockQty>=0&&v.stockQty<=2147483647&&typeof v.available==='boolean';
}
export function sharedCatalogueOperations({api,headers,writeHeaders,bounded}:ClientContext){
 const check=(q:string,after:number)=>{if(q.trim()!==q||Array.from(q).length>120||!Number.isSafeInteger(after)||after<0)throw new ServiceError(400)};
 return {
  operatorLegacyCatalogue:(s:Session,after=0)=>bounded(async signal=>{
   if(!Number.isSafeInteger(after)||after<0)throw new ServiceError(400);
   const r=await api.GET('/operator/catalogue/legacy',{signal,headers:headers(s),params:{query:{after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const data:unknown=r.data;
   if(!Array.isArray(data)||data.length>50||data.some((x,i)=>!record(x)||!storeId(x.itemId)||!storeId(x.storeId)||
    x.itemId<=after||(i>0&&x.itemId<=data[i-1].itemId)||typeof x.storeName!=='string'||typeof x.title!=='string'||
    !revision(x.revision)||typeof x.gtin!=='string'||(x.gtin!==''&&normalizeGTIN(x.gtin)!==x.gtin)))throw new ServiceError(503);
   return data as OperatorLegacyCatalogueItem[];
  }),
  operatorLinkSharedIdentity:(s:Session,storeIdValue:number,itemId:number,variantId:number,revisionValue:string)=>bounded(async signal=>{
   if(!storeId(storeIdValue)||!storeId(itemId)||!storeId(variantId)||!revision(revisionValue))throw new ServiceError(400);
   const r=await api.POST('/operator/catalogue/legacy/{storeId}/items/{itemId}/link',{signal,headers:writeHeaders(s),
    params:{path:{storeId:storeIdValue,itemId}},body:{variantId,revision:revisionValue}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(r.data?.itemId!==itemId)throw new ServiceError(503);
  }),
  reviewOperatorSharedCatalogue:(s:Session,body:SharedCatalogueReviewInput)=>bounded(async signal=>{
   const r=await api.POST('/operator/catalogue/review',{signal,headers:writeHeaders(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const data:unknown=r.data;
   if(!Array.isArray(data)||data.length>50)throw new ServiceError(503);
   return data.map((x):SharedCatalogueReviewMatch=>{
    if(!record(x)||!['gtin','variant','product'].includes(String(x.reason)))throw new ServiceError(503);
    return {reason:x.reason as SharedCatalogueReviewMatch['reason'],variant:variant(x.variant)};
   });
  }),
  operatorSharedVariantStores:(s:Session,id:number,after=0)=>bounded(async signal=>{
   if(!storeId(id)||!Number.isSafeInteger(after)||after<0)throw new ServiceError(400);
   const r=await api.GET('/operator/catalogue/variants/{id}/stores',{signal,headers:headers(s),params:{path:{id},query:{after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows:unknown=r.data;
   if(!Array.isArray(rows)||rows.length>50||rows.some((x,i)=>!record(x)||!storeId(x.storeId)||typeof x.name!=='string'||
    x.storeId<=after||(i>0&&x.storeId<=rows[i-1].storeId)))throw new ServiceError(503);
   return rows as SharedCatalogueStore[];
  }),
  operatorSharedCatalogue:(s:Session,q='',after=0)=>bounded(async signal=>{
   check(q,after);
   const r=await api.GET('/operator/catalogue/variants',{signal,headers:headers(s),params:{query:{q,after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return page(r.data);
  }),
  storeSharedCatalogue:(s:Session,id:number,q='',after=0)=>bounded(async signal=>{
   check(q,after);if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/shared-catalogue',{signal,headers:headers(s),params:{path:{id},query:{q,after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return page(r.data);
  }),
  createOperatorSharedProduct:(s:Session,body:SharedCatalogueProductInput)=>bounded(async signal=>{
   const r=await api.POST('/operator/catalogue/products',{signal,headers:writeHeaders(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);return variant(r.data);
  }),
  addOperatorSharedVariant:(s:Session,id:number,body:SharedCatalogueAddVariantInput)=>bounded(async signal=>{
   if(!storeId(id)||!revision(body.revision))throw new ServiceError(400);
   const r=await api.POST('/operator/catalogue/products/{id}/variants',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const row=variant(r.data);if(row.productId!==id)throw new ServiceError(503);return row;
  }),
  updateOperatorSharedProduct:(s:Session,id:number,body:SharedCatalogueUpdateInput)=>bounded(async signal=>{
   if(!storeId(id)||!revision(body.revision))throw new ServiceError(400);
   const r=await api.PUT('/operator/catalogue/products/{id}',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!r.data||!revision(r.data.revision))throw new ServiceError(503);return r.data.revision;
  }),
  updateOperatorSharedVariant:(s:Session,id:number,body:SharedCatalogueVariantUpdateInput)=>bounded(async signal=>{
   if(!storeId(id)||!revision(body.revision))throw new ServiceError(400);
   const r=await api.PUT('/operator/catalogue/variants/{id}',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const row=variant(r.data);if(row.variantId!==id)throw new ServiceError(503);return row;
  }),
  createStoreSharedCatalogueOffer:(s:Session,id:number,body:SharedCatalogueOfferInput)=>bounded(async signal=>{
   if(!storeId(id)||!validSharedCatalogueOffer(body))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/shared-catalogue-offers',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const d=r.data;
   if(!d||d.storeId!==id||d.requestId!==body.requestId||d.variantId!==body.variantId||!storeId(d.itemId))throw new ServiceError(503);
   return d as SharedCatalogueOfferReceipt;
  }),
 };
}
