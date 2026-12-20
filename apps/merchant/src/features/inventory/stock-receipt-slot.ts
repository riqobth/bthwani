import {validStockReceiptInput,type StockReceiptInput} from '@bthwani/api-client';
import type {StockTransferStorage} from './stock-transfer-slot';

type Pending={storeId:number;itemId:number;input:StockReceiptInput};
function valid(value:Pending):boolean{
 return !!value&&typeof value==='object'&&Object.keys(value).length===3&&
  Number.isSafeInteger(value.storeId)&&value.storeId>0&&Number.isSafeInteger(value.itemId)&&value.itemId>0&&
  validStockReceiptInput(value.input);
}
export function stockReceiptSlot(scope:string,stockId:string,storage:StockTransferStorage,environment?:string){
 const root='bthwani.merchant.stock-receipt.v1.';
 const key=environment?`${root}native.${environment}.${scope}.${stockId}`:`${root}${scope}.${stockId}`;
 function read():Pending|'unavailable'|null{
  try{
   const raw=storage.read(key);
   if(!raw)return null;
   const value=JSON.parse(raw) as Pending;
   return valid(value)&&value.input.stockId===stockId?value:'unavailable';
  }catch{return 'unavailable'}
 }
 function write(value:Pending){
  try{if(!valid(value)||value.input.stockId!==stockId)return false;storage.write(key,JSON.stringify(value));return true}catch{return false}
 }
 function remove(requestId:string){
  const saved=read();
  if(!saved||saved==='unavailable'||saved.input.requestId!==requestId)return;
  try{storage.clear(key)}catch{}
 }
 return {read,write,remove};
}
