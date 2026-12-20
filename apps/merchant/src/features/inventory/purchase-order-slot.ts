import {validPurchaseOrderInput,validStockReceiptInput,type PurchaseOrderInput,type StockReceiptInput} from '@bthwani/api-client';
import type {StockTransferStorage} from './stock-transfer-slot';

export type PurchaseCommand={storeId:number;itemId:number;stockId:string}&(
 {kind:'create';input:PurchaseOrderInput}|{kind:'receive';orderId:string;input:StockReceiptInput});
const uuid=(v:unknown)=>typeof v==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v)&&v!=='00000000-0000-0000-0000-000000000000';
function valid(v:PurchaseCommand):boolean{
 return !!v&&typeof v==='object'&&Number.isSafeInteger(v.storeId)&&v.storeId>0&&Number.isSafeInteger(v.itemId)&&v.itemId>0&&
  uuid(v.stockId)&&(v.kind==='create'?Object.keys(v).length===5&&validPurchaseOrderInput(v.input):
   v.kind==='receive'&&Object.keys(v).length===6&&uuid(v.orderId)&&validStockReceiptInput(v.input)&&v.input.stockId===v.stockId);
}
export function purchaseOrderSlot(scope:string,stockId:string,storage:StockTransferStorage,environment?:string){
 const root='bthwani.merchant.purchase-order.v1.';
 const key=environment?`${root}native.${environment}.${scope}.${stockId}`:`${root}${scope}.${stockId}`;
 function read():PurchaseCommand|'unavailable'|null{
  try{
   const raw=storage.read(key);
   if(!raw)return null;
   const value=JSON.parse(raw) as PurchaseCommand;
   return valid(value)&&value.stockId===stockId?value:'unavailable';
  }catch{return 'unavailable'}
 }
 function write(value:PurchaseCommand){
  try{if(!valid(value)||value.stockId!==stockId)return false;storage.write(key,JSON.stringify(value));return true}catch{return false}
 }
 function remove(request:string){
  const saved=read();
  if(!saved||saved==='unavailable'||saved.input.requestId!==request)return;
  try{storage.clear(key)}catch{}
 }
 return {read,write,remove};
}
