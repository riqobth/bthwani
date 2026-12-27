import type {ClientContext} from '../../client-context';
import type {BundleComponent,BundleRecipe,BundleRecipeInput,BundlePublication,BundlePublicationCommand,BundlePublicationReceipt,PublicBundle} from './contracts';
import type {Session} from '../identity/contracts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,record,storeId,validDraftText} from '../../validation/primitives';
import {parseOffer} from './catalog-validation';

function validName(v:unknown):v is string{
 return typeof v==='string'&&v.length>0&&v.trim()===v&&Array.from(v).length<=120&&validDraftText(v);
}
function validComponents(v:unknown):v is BundleComponent[]{
 return Array.isArray(v)&&v.length>=1&&v.length<=50&&v.every(c=>record(c)&&Object.keys(c).length===2&&
  storeId(c.itemId)&&Number.isInteger(c.quantity)&&Number(c.quantity)>=1&&Number(c.quantity)<=10000)&&
  new Set(v.map(c=>c.itemId)).size===v.length;
}
export function validBundleRecipeInput(v:unknown):v is BundleRecipeInput{
 return record(v)&&Object.keys(v).length===3&&isNonNilUuid(v.requestId)&&v.requestId===v.requestId.toLowerCase()&&
  validName(v.name)&&validComponents(v.components);
}
function recipe(v:unknown,id:number):BundleRecipe{
 if(!record(v)||Object.keys(v).length!==5||!isNonNilUuid(v.id)||v.id!==v.id.toLowerCase()||
  v.storeId!==id||!validBundleRecipeInput({requestId:v.requestId,name:v.name,components:v.components})||
  !(v.components as BundleComponent[]).every((c,i,a)=>i===0||(a[i-1]?.itemId??0)<c.itemId))throw new ServiceError(503);
 return v as BundleRecipe;
}
export function validBundlePublicationCommand(v:unknown):v is BundlePublicationCommand{
 return record(v)&&Object.keys(v).length===3&&isNonNilUuid(v.requestId)&&v.requestId===v.requestId.toLowerCase()&&
  Number.isInteger(v.expectedRevision)&&Number(v.expectedRevision)>=0&&Number(v.expectedRevision)<2147483647&&typeof v.published==='boolean';
}
function publication(v:unknown,id:string):BundlePublication{
 if(!record(v)||Object.keys(v).length!==3||v.recipeId!==id||typeof v.published!=='boolean'||
  !Number.isInteger(v.revision)||Number(v.revision)<0||Number(v.revision)>2147483647||(v.revision===0&&v.published))throw new ServiceError(503);
 return v as BundlePublication;
}
function publicBundle(v:unknown,store:number):PublicBundle{
 if(!record(v)||Object.keys(v).length!==4||!isNonNilUuid(v.id)||v.id!==v.id.toLowerCase()||!validName(v.name)||
  !Number.isInteger(v.maxBundles)||Number(v.maxBundles)<1||Number(v.maxBundles)>2147483647||
  !Array.isArray(v.components)||v.components.length<1||v.components.length>50)throw new ServiceError(503);
 let previous=0,currency='',total=0n;
 const components=v.components.map(c=>{
  if(!record(c)||Object.keys(c).length!==2||!Number.isInteger(c.quantity)||Number(c.quantity)<1||Number(c.quantity)>10000)throw new ServiceError(503);
  const offer=parseOffer(c.offer),quantity=Number(c.quantity);
  if(offer.storeId!==store||offer.id<=previous||BigInt(quantity)*BigInt(Number(v.maxBundles))>BigInt(offer.stockQty)||
   (currency&&currency!==offer.currency))throw new ServiceError(503);
  previous=offer.id;currency=offer.currency;total+=BigInt(offer.priceMinor)*BigInt(quantity);
  return {quantity,offer};
 });
 if(total>BigInt(Number.MAX_SAFE_INTEGER))throw new ServiceError(503);
 return {id:v.id,name:v.name,maxBundles:Number(v.maxBundles),components};
}
export function bundleRecipeOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  bundlePublication:(s:Session,id:number,recipeId:string)=>bounded(async signal=>{
   if(!storeId(id)||!isNonNilUuid(recipeId))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/bundle-recipes/{recipeId}/publication',{signal,headers:headers(s),params:{path:{id,recipeId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return publication(r.data,recipeId);
  }),
  setBundlePublication:(s:Session,id:number,recipeId:string,input:BundlePublicationCommand)=>bounded(async signal=>{
   if(!storeId(id)||!isNonNilUuid(recipeId)||!validBundlePublicationCommand(input))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/bundle-recipes/{recipeId}/publication',{signal,headers:writeHeaders(s),params:{path:{id,recipeId}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const out=r.data;
   if(!out||Object.keys(out).length!==4||out.recipeId!==recipeId||out.requestId!==input.requestId||
    out.published!==input.published||out.revision!==input.expectedRevision+1)throw new ServiceError(503);
   return out as BundlePublicationReceipt;
  }),
  publicBundleRecipes:(id:number,after?:string)=>bounded(async signal=>{
   if(!storeId(id)||(after!==undefined&&!isNonNilUuid(after)))throw new ServiceError(400);
   const r=await api.GET('/public/stores/{id}/bundle-recipes',{signal,params:{path:{id},query:{after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>24)throw new ServiceError(503);
   let previous=after??'';
   return r.data.map(v=>{const out=publicBundle(v,id);if(out.id<=previous)throw new ServiceError(503);previous=out.id;return out});
  }),
  saveBundleRecipe:(s:Session,id:number,input:BundleRecipeInput)=>bounded(async signal=>{
   if(!storeId(id)||!validBundleRecipeInput(input))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/bundle-recipes',{signal,headers:writeHeaders(s),params:{path:{id}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const out=recipe(r.data,id);
   if(out.requestId!==input.requestId||out.name!==input.name||out.components.length!==input.components.length||
    out.components.some(c=>!input.components.some(i=>i.itemId===c.itemId&&i.quantity===c.quantity)))throw new ServiceError(503);
   return out;
  }),
  bundleRecipes:(s:Session,id:number,after?:string)=>bounded(async signal=>{
   if(!storeId(id)||(after!==undefined&&!isNonNilUuid(after)))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/bundle-recipes',{signal,headers:headers(s),params:{path:{id},query:{after}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>50)throw new ServiceError(503);
   let previous=after??'';
   return r.data.map(v=>{const out=recipe(v,id);if(out.id<=previous)throw new ServiceError(503);previous=out.id;return out});
  })
 };
}
