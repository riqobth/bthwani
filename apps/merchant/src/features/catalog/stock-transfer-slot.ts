import {validStockTransferInput,type StockTransferInput} from '@bthwani/api-client';

export class StockTransferStorageError extends Error {}

export type PendingStockTransfer={storeId:number;itemId:number;input:StockTransferInput};
const validId=(value:unknown)=>typeof value==='number'&&Number.isSafeInteger(value)&&value>0;

function parse(raw:string):PendingStockTransfer|'unavailable'{
 const value=JSON.parse(raw) as PendingStockTransfer;
 if(!value||typeof value!=='object'||Object.keys(value).length!==3||!validId(value.storeId)||
   !validId(value.itemId)||!value.input||typeof value.input!=='object'||
   Object.keys(value.input).length!==5||!validStockTransferInput(value.input))return 'unavailable';
 return value;
}

// Tab-local on Web; the native workspace retains only the in-process intent.
// Neither storage nor the scope key authorizes the inventory command.
export function stockTransferSlot(scope:string,stockId:string,memory:Map<string,PendingStockTransfer>,web:boolean){
 const key=`bthwani.merchant.stock-transfer.v1.${scope}.${stockId}`;
 function read():PendingStockTransfer|'unavailable'|null{
  if(!web)return memory.get(key)??null;
  try{
   const raw=window.sessionStorage.getItem(key);
   return raw===null?null:parse(raw);
  }catch{return 'unavailable'}
 }
 function write(value:PendingStockTransfer){
  if(!web){memory.set(key,value);return true}
  try{window.sessionStorage.setItem(key,JSON.stringify(value));return true}
  catch{return false}
 }
 function remove(requestId:string){
  const saved=read();
  if(!saved||saved==='unavailable'||saved.input.requestId!==requestId)return;
  if(!web){memory.delete(key);return}
  // A failed cleanup leaves only a safe exact retry, never a different command.
  try{window.sessionStorage.removeItem(key)}catch{}
 }
 return {read,write,remove};
}
