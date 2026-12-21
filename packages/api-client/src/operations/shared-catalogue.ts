import type {ClientContext} from '../client-context';
import type {Session,CataloguePromotionInput,CatalogueProposal,CatalogueProposalInput,CatalogueProposalDecision,OperatorLegacyCatalogueItem,SharedCatalogueReviewInput,SharedCatalogueReviewMatch,SharedCatalogueVariant,SharedCatalogueStore,SharedCatalogueProductInput,SharedCatalogueAddVariantInput,SharedCatalogueUpdateInput,SharedCatalogueVariantUpdateInput,SharedCatalogueOfferInput,SharedCatalogueOfferReceipt} from '../contracts';
import {ServiceError} from '../service-error';
import {isNonNilUuid,nonnegativeMinor,record,storeId,validCurrencyCode} from '../validation/primitives';
import {normalizeGTIN} from './gtin';

function revision(v:unknown):v is string{return typeof v==='string'&&/^[1-9][0-9]{0,17}$/.test(v)}
function validAttributes(v:unknown){
 return record(v)&&!Array.isArray(v)&&Object.values(v).every(x=>['string','number','boolean'].includes(typeof x));
}
function variant(v:unknown):SharedCatalogueVariant{
 if(!record(v)||!storeId(v.productId)||!storeId(v.variantId)||typeof v.title!=='string'||!v.title||
  typeof v.brand!=='string'||typeof v.label!=='string'||!v.label||!revision(v.revision)||
  (v.scopeStoreId!==null&&!storeId(v.scopeStoreId))||typeof v.gtin!=='string'||(v.gtin!==''&&normalizeGTIN(v.gtin)!==v.gtin)||!validAttributes(v.attributes))throw new ServiceError(503);
 return v as SharedCatalogueVariant;
}
function page(v:unknown,after:number){
 if(!Array.isArray(v)||v.length>50)throw new ServiceError(503);
 const rows=v.map(variant);
 let cursor=after;
 for(const row of rows){if(row.variantId<=cursor)throw new ServiceError(503);cursor=row.variantId;}
 return rows;
}
export function validSharedCatalogueOffer(v:SharedCatalogueOfferInput){
 return !!v&&isNonNilUuid(v.requestId)&&storeId(v.variantId)&&typeof v.unit==='string'&&v.unit.trim()===v.unit&&v.unit.length>0&&Array.from(v.unit).length<=40&&
  nonnegativeMinor(v.priceMinor)&&validCurrencyCode(v.currency)&&
  Number.isInteger(v.stockQty)&&v.stockQty>=0&&v.stockQty<=2147483647&&typeof v.available==='boolean';
}
export function sharedCatalogueOperations({api,headers,writeHeaders,bounded}:ClientContext){
 const check=(q:string,after:number)=>{if(q.trim()!==q||Array.from(q).length>120||!Number.isSafeInteger(after)||after<0)throw new ServiceError(400)};
 function proposal(v:unknown):CatalogueProposal{
  if(!record(v)||!storeId(v.id)||!storeId(v.storeId)||typeof v.storeName!=='string'||
   (v.scope!=='shared'&&v.scope!=='store')||typeof v.title!=='string'||!v.title||
   typeof v.brand!=='string'||typeof v.label!=='string'||!v.label||!validAttributes(v.attributes)||
   typeof v.gtin!=='string'||(v.gtin!==''&&normalizeGTIN(v.gtin)!==v.gtin)||
   (v.state!=='pending'&&v.state!=='approved'&&v.state!=='rejected')||typeof v.note!=='string')throw new ServiceError(503);
  if(v.promotionVariants!==null){
   if(!Array.isArray(v.promotionVariants)||!v.promotionVariants.length||v.scope!=='shared'||
    v.promotionVariants.some(x=>variant(x).scopeStoreId!==v.storeId))throw new ServiceError(503);
   const variants=v.promotionVariants;
   if(!Array.isArray(v.promotionImages)||v.promotionImages.length!==variants.length||
    v.promotionImages.some((image,i)=>!record(image)||image.variantId!==variants[i]?.variantId||
     typeof image.digest!=='string'||(image.digest!==''&&!/^[0-9a-f]{64}$/.test(image.digest))))throw new ServiceError(503);
  }else if(v.promotionImages!==null){
   throw new ServiceError(503);
  }
  if(v.state==='approved'){
   const row=variant(v.variant);
   if(row.scopeStoreId!==(v.scope==='store'?v.storeId:null))throw new ServiceError(503);
  }else if(v.variant!==null)throw new ServiceError(503);
  return v as CatalogueProposal;
 }
 function proposals(v:unknown,after:number){
  if(!Array.isArray(v)||v.length>50)throw new ServiceError(503);
  const rows=v.map(proposal);
  let cursor=after;
  for(const row of rows){if(row.id<=cursor)throw new ServiceError(503);cursor=row.id;}
  return rows;
 }
 return {
  requestCataloguePromotion:(s:Session,id:number,body:CataloguePromotionInput)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(body.variantId)||!isNonNilUuid(body.requestId)||body.consent!==true)throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/catalogue-promotions',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const row=proposal(r.data);
   if(row.storeId!==id||row.scope!=='shared'||!row.promotionVariants?.some(v=>v.variantId===body.variantId))throw new ServiceError(503);
   return row;
  }),
  storeCatalogueProposals:(s:Session,id:number,after=0)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);check('',after);
   const r=await api.GET('/stores/{id}/catalogue-proposals',{signal,headers:headers(s),params:{path:{id},query:{after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows=proposals(r.data,after);if(rows.some(x=>x.storeId!==id))throw new ServiceError(503);return rows;
  }),
  submitCatalogueProposal:(s:Session,id:number,body:CatalogueProposalInput)=>bounded(async signal=>{
   if(!storeId(id)||!isNonNilUuid(body.requestId))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/catalogue-proposals',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const row=proposal(r.data);
   if(row.storeId!==id||row.scope!==body.scope||row.title!==body.title||row.brand!==body.brand||
    row.label!==body.label||row.gtin!==body.gtin)throw new ServiceError(503);
   return row;
  }),
  catalogueProposalCandidates:(s:Session,id:number,q='',after=0)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);check(q,after);
   const r=await api.GET('/operator/catalogue/proposals/{id}/candidates',{signal,headers:headers(s),params:{path:{id},query:{q,after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return page(r.data,after);
  }),
  operatorCatalogueProposals:(s:Session,after=0,pending=true)=>bounded(async signal=>{
   check('',after);
   const r=await api.GET('/operator/catalogue/proposals',{signal,headers:headers(s),params:{query:{after,pending}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);return proposals(r.data,after);
  }),
  resolveCatalogueProposal:(s:Session,id:number,body:CatalogueProposalDecision)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.POST('/operator/catalogue/proposals/{id}/decision',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const row=proposal(r.data);if(row.id!==id||row.state==='pending')throw new ServiceError(503);return row;
  }),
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
    if(!record(x)||(x.reason!=='gtin'&&x.reason!=='variant'&&x.reason!=='product'))throw new ServiceError(503);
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
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows=page(r.data,after);if(rows.some(v=>v.scopeStoreId!==null))throw new ServiceError(503);return rows;
  }),
  storeSharedCatalogue:(s:Session,id:number,q='',after=0)=>bounded(async signal=>{
   check(q,after);if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/shared-catalogue',{signal,headers:headers(s),params:{path:{id},query:{q,after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const rows=page(r.data,after);if(rows.some(v=>v.scopeStoreId!==null&&v.scopeStoreId!==id))throw new ServiceError(503);return rows;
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
