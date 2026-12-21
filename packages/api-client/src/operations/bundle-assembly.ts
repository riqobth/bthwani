import type {ClientContext} from '../client-context';
import type {BundleAssemblyInput,BundleAssemblyReceipt,Session} from '../contracts';
import {ServiceError} from '../service-error';
import {isNonNilUuid,record,storeId} from '../validation/primitives';

const uuid=(v:unknown):v is string=>isNonNilUuid(v)&&v===v.toLowerCase();
const integer=(v:unknown,min:number,max:number):v is number=>Number.isInteger(v)&&Number(v)>=min&&Number(v)<=max;
export function validBundleAssemblyInput(v:unknown):v is BundleAssemblyInput{
 return record(v)&&Object.keys(v).length===4&&uuid(v.requestId)&&uuid(v.recipeId)&&storeId(v.outputItemId)&&integer(v.bundles,1,10000);
}
function receipt(v:unknown,store:number,request:string):BundleAssemblyReceipt{
 if(!record(v)||Object.keys(v).length!==6||!validBundleAssemblyInput({requestId:v.requestId,recipeId:v.recipeId,outputItemId:v.outputItemId,bundles:v.bundles})||
  v.storeId!==store||v.requestId!==request||!Array.isArray(v.movements)||v.movements.length<2||v.movements.length>51)throw new ServiceError(503);
 const seen=new Set<string>();let incoming=0;
 for(const m of v.movements){
  if(!record(m)||Object.keys(m).length!==5||!uuid(m.stockId)||seen.has(m.stockId)||!integer(m.quantity,1,2147483647)||
   !integer(m.availableBefore,0,2147483647)||!integer(m.availableAfter,0,2147483647))throw new ServiceError(503);
  seen.add(m.stockId);
  if(m.kind==='assembly_in'){
   incoming++;if(m.quantity!==v.bundles||m.availableAfter-m.availableBefore!==m.quantity)throw new ServiceError(503);
  }else if(m.kind!=='assembly_out'||m.availableBefore-m.availableAfter!==m.quantity)throw new ServiceError(503);
 }
 if(incoming!==1)throw new ServiceError(503);
 return v as BundleAssemblyReceipt;
}
export function bundleAssemblyOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  assembleStoreBundle:(s:Session,id:number,input:BundleAssemblyInput)=>bounded(async signal=>{
   if(!storeId(id)||!validBundleAssemblyInput(input))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/bundle-assemblies',{signal,headers:writeHeaders(s),params:{path:{id}},body:input});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const out=receipt(r.data,id,input.requestId);
   if(out.recipeId!==input.recipeId||out.outputItemId!==input.outputItemId||out.bundles!==input.bundles)throw new ServiceError(503);
   return out;
  }),
  bundleAssembly:(s:Session,id:number,requestId:string)=>bounded(async signal=>{
   if(!storeId(id)||!uuid(requestId))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/bundle-assemblies/{requestId}',{signal,headers:headers(s),params:{path:{id,requestId}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return receipt(r.data,id,requestId);
  })
 };
}
