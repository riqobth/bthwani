import type {ClientContext} from '../client-context';
import type {BundleComponent,BundleRecipe,BundleRecipeInput,Session} from '../contracts';
import {ServiceError} from '../service-error';
import {isNonNilUuid,record,storeId,validDraftText} from '../validation/primitives';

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
  !(v.components as BundleComponent[]).every((c,i,a)=>i===0||a[i-1]!.itemId<c.itemId))throw new ServiceError(503);
 return v as BundleRecipe;
}
export function bundleRecipeOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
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
