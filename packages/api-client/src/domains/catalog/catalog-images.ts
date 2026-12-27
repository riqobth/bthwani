import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {record,storeId} from '../../validation/primitives';

const digestPattern=/^[0-9a-f]{64}$/;
export function validCatalogBase64(value:unknown):value is string {
 return typeof value==='string'&&value.length>0&&value.length<=2796204&&value.length%4===0&&
  /^[A-Za-z0-9+/]+={0,2}$/.test(value);
}
function imageResult(data:unknown){
 if(!record(data)||Object.keys(data).length!==2||typeof data.digest!=='string'||typeof data.base64!=='string'||
  (data.digest===''?data.base64!=='':!digestPattern.test(data.digest)||!validCatalogBase64(data.base64)))throw new ServiceError(503);
 return {digest:data.digest,base64:data.base64};
}
export function catalogImageOperations({api,apiUrl,headers,writeHeaders,bounded}:ClientContext){
 const valid=(store:number,item:number)=>storeId(store)&&storeId(item);
 return {
  storePrivateVariantImage:(session:Session,id:number,variantId:number)=>bounded(async signal=>{
   if(!valid(id,variantId))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/catalogue/variants/{variantId}/image',{signal,headers:headers(session),params:{path:{id,variantId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return imageResult(r.data);
  }),
  setStorePrivateVariantImage:(session:Session,id:number,variantId:number,expected:string,base64:string,rightsReference:string,rightsConfirmed:boolean)=>bounded(async signal=>{
   if(!valid(id,variantId)||(expected!==''&&!digestPattern.test(expected))||(base64!==''&&(!validCatalogBase64(base64)||!rightsConfirmed||!rightsReference.trim()||rightsReference.length>240)))throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/catalogue/variants/{variantId}/image',{signal,headers:writeHeaders(session),
    params:{path:{id,variantId}},body:{expected,base64,rightsReference,rightsConfirmed}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const image=imageResult(r.data);
   if((base64==='')!==(image.digest===''))throw new ServiceError(503);
   return image;
  }),
  storePrivateItemImage:(session:Session,id:number,itemId:number)=>bounded(async signal=>{
   if(!valid(id,itemId))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/catalogue/items/{itemId}/image',{signal,headers:headers(session),params:{path:{id,itemId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return imageResult(r.data);
  }),
  setStorePrivateItemImage:(session:Session,id:number,itemId:number,expected:string,base64:string,rightsReference:string,rightsConfirmed:boolean)=>bounded(async signal=>{
   if(!valid(id,itemId)||(expected!==''&&!digestPattern.test(expected))||(base64!==''&&(!validCatalogBase64(base64)||!rightsConfirmed||!rightsReference.trim()||rightsReference.length>240)))throw new ServiceError(400);
   const r=await api.PUT('/stores/{id}/catalogue/items/{itemId}/image',{signal,headers:writeHeaders(session),
    params:{path:{id,itemId}},body:{expected,base64,rightsReference,rightsConfirmed}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const image=imageResult(r.data);
   if((base64==='')!==(image.digest===''))throw new ServiceError(503);
   return image;
  }),
  operatorSharedVariantImage:(session:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/operator/catalogue/variants/{id}/image',{signal,headers:headers(session),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return imageResult(r.data);
  }),
  setOperatorSharedVariantImage:(session:Session,id:number,expected:string,base64:string)=>bounded(async signal=>{
   if(!storeId(id)||(expected!==''&&!digestPattern.test(expected))||(base64!==''&&!validCatalogBase64(base64)))throw new ServiceError(400);
   const r=await api.PUT('/operator/catalogue/variants/{id}/image',{signal,headers:writeHeaders(session),params:{path:{id}},body:{expected,base64}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const image=imageResult(r.data);
   if((base64==='')!==(image.digest===''))throw new ServiceError(503);
   return image;
  }),
  publicCatalogImages:(id:number,itemIds?:number[])=>bounded(async signal=>{
   if(!storeId(id)||(itemIds!==undefined&&(!Array.isArray(itemIds)||itemIds.length>24||
    itemIds.some(item=>!storeId(item))||new Set(itemIds).size!==itemIds.length)))throw new ServiceError(400);
   if(itemIds?.length===0)return [];
   const r=await api.GET('/public/stores/{id}/item-images',{signal,params:{path:{id},query:itemIds?{itemIds:itemIds.join(',')}:undefined}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data))throw new ServiceError(503);
   const seen=new Set<number>();
   return r.data.map(v=>{
    if(!record(v)||Object.keys(v).length!==2||!storeId(v.itemId)||seen.has(v.itemId)||
     (itemIds!==undefined&&!itemIds.includes(v.itemId))||typeof v.digest!=='string'||!digestPattern.test(v.digest))throw new ServiceError(503);
    seen.add(v.itemId);return {itemId:v.itemId,uri:apiUrl+'/public/stores/'+id+'/items/'+v.itemId+'/images/'+v.digest};
   });
  })
 };
}
