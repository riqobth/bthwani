import {validBundleRecipeInput,type BundleRecipeInput} from '@bthwani/api-client';
import type {StockTransferStorage} from '../inventory/stock-transfer-slot';

export function bundleRecipeSlot(scope:string,storeId:number,storage:StockTransferStorage,environment?:string){
 const key='bthwani.merchant.bundle-recipe.v1.'+(environment?'native.'+environment+'.':'')+scope+'.'+storeId;
 function read():BundleRecipeInput|'unavailable'|null{
  try{
   const raw=storage.read(key);
   if(raw===null||raw==='')return null;
   const input:unknown=JSON.parse(raw);
   return validBundleRecipeInput(input)?input:'unavailable';
  }catch{return 'unavailable'}
 }
 return {
  read,
  write(input:BundleRecipeInput){
   try{if(read()!==null||!validBundleRecipeInput(input))return false;storage.write(key,JSON.stringify(input));return true}
   catch{return false}
  },
  remove(requestId:string){
   const input=read();
   if(!input||input==='unavailable'||input.requestId!==requestId)return;
   try{storage.clear(key)}catch{}
  }
 };
}
