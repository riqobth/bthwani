import {validPurchaseBatchInput,type PurchaseBatchInput} from '@bthwani/api-client';
import type {StockTransferStorage} from './stock-transfer-slot';

export function purchaseBatchSlot(scope:string,storeId:number,storage:StockTransferStorage,environment?:string){
 const key='bthwani.merchant.purchase-batch.v1.'+(environment?'native.'+environment+'.':'')+scope+'.'+storeId;
 function read():PurchaseBatchInput|'unavailable'|null{
  try{const raw=storage.read(key);if(!raw)return null;const v:unknown=JSON.parse(raw);return validPurchaseBatchInput(v)?v:'unavailable'}
  catch{return 'unavailable'}
 }
 function write(input:PurchaseBatchInput){
  try{if(!validPurchaseBatchInput(input))return false;storage.write(key,JSON.stringify(input));return true}catch{return false}
 }
 function remove(requestId:string){
  const saved=read();if(!saved||saved==='unavailable'||saved.requestId!==requestId)return;
  try{storage.clear(key)}catch{}
 }
 return {read,write,remove};
}
