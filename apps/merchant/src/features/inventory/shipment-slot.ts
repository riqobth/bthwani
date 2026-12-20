import {validStockShipmentInput,type StockShipmentInput} from '@bthwani/api-client';
import type {StockTransferStorage} from './stock-transfer-slot';
export type ShipmentCommand={storeId:number;itemId:number;stockId:string;input:StockShipmentInput};
function valid(v:ShipmentCommand){
 return !!v&&typeof v==='object'&&Object.keys(v).length===4&&Number.isSafeInteger(v.storeId)&&v.storeId>0&&
  Number.isSafeInteger(v.itemId)&&v.itemId>0&&typeof v.stockId==='string'&&validStockShipmentInput(v.input)&&
  (v.input.action!=='dispatch'||v.input.stockId===v.stockId);
}
export function shipmentSlot(scope:string,stockId:string,storage:StockTransferStorage,environment?:string){
 const root='bthwani.merchant.stock-shipment.v1.';
 const key=environment?`${root}native.${environment}.${scope}.${stockId}`:`${root}${scope}.${stockId}`;
 function read():ShipmentCommand|'unavailable'|null{
  try{
   const raw=storage.read(key);if(!raw)return null;
   const v=JSON.parse(raw) as ShipmentCommand;
   return valid(v)&&v.stockId===stockId?v:'unavailable';
  }catch{return 'unavailable'}
 }
 function write(v:ShipmentCommand){
  try{if(!valid(v)||v.stockId!==stockId)return false;storage.write(key,JSON.stringify(v));return true}catch{return false}
 }
 function remove(request:string){
  const v=read();if(!v||v==='unavailable'||v.input.requestId!==request)return;
  try{storage.clear(key)}catch{}
 }
 return {read,write,remove};
}
