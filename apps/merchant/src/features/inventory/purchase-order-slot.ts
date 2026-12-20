import {validRejectionInput,validPurchaseOrderInput,validStockReceiptInput,validPurchaseLotInput,validSupplierInput,type PurchaseOrderInput,type StockReceiptInput,type SupplierInput} from '@bthwani/api-client';
import type {StockTransferStorage} from './stock-transfer-slot';
export type SupplierStatusCommand={requestId:string;supplierId:string;revision:string;active:boolean};
export type PurchaseCommand={storeId:number;itemId:number;stockId:string}&(
 {kind:'create';input:PurchaseOrderInput}|{kind:'receive';orderId:string;input:StockReceiptInput;lot?:{lotCode:string;expiresOn?:string}}|
 {kind:'cancel';orderId:string;input:{requestId:string;stockId:string;quantity:number}}|
 {kind:'reject';orderId:string;input:{requestId:string;stockId:string;quantity:number;reference:string;reason:string}}|
 {kind:'supplier';input:SupplierInput}|{kind:'supplier-status';input:SupplierStatusCommand});
const uuid=(v:unknown)=>typeof v==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v)&&v!=='00000000-0000-0000-0000-000000000000';
function valid(v:PurchaseCommand):boolean{
 if(!v||typeof v!=='object'||!Number.isSafeInteger(v.storeId)||v.storeId<1||!Number.isSafeInteger(v.itemId)||v.itemId<1||!uuid(v.stockId))return false;
 if(v.kind==='create')return Object.keys(v).length===5&&validPurchaseOrderInput(v.input);
 if(v.kind==='reject')return Object.keys(v).length===6&&uuid(v.orderId)&&validRejectionInput(v.input)&&v.input.stockId===v.stockId;
 if(v.kind==='cancel')return Object.keys(v).length===6&&uuid(v.orderId)&&!!v.input&&Object.keys(v.input).length===3&&
  uuid(v.input.requestId)&&v.input.stockId===v.stockId&&Number.isInteger(v.input.quantity)&&v.input.quantity>0&&v.input.quantity<=2147483647;
 if(v.kind==='receive')return Object.keys(v).length===(v.lot?7:6)&&uuid(v.orderId)&&validStockReceiptInput(v.input)&&v.input.stockId===v.stockId&&
  (!v.lot||typeof v.lot==='object'&&Object.keys(v.lot).every(k=>k==='lotCode'||k==='expiresOn')&&validPurchaseLotInput({...v.input,...v.lot}));
 if(v.kind==='supplier')return Object.keys(v).length===5&&validSupplierInput(v.input);
 if(v.kind==='supplier-status')return Object.keys(v).length===5&&!!v.input&&Object.keys(v.input).length===4&&
  uuid(v.input.requestId)&&uuid(v.input.supplierId)&&/^[1-9][0-9]{0,18}$/.test(v.input.revision)&&typeof v.input.active==='boolean';
 return false;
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
