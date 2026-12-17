import { validStockTransferInput,type StockTransferInput } from '@bthwani/api-client';

export class StockTransferStorageError extends Error {}

export type PendingStockTransfer={storeId:number;itemId:number;input:StockTransferInput};
export type StockTransferStorage={
 read:(key:string)=>string|null;
 write:(key:string,value:string)=>void;
 clear:(key:string)=>void;
};
const validId=(value:unknown)=>typeof value==='number'&&Number.isSafeInteger(value)&&value>0;

function valid(value:PendingStockTransfer):boolean{
 return !!value&&typeof value==='object'&&Object.keys(value).length===3&&validId(value.storeId)&&
   validId(value.itemId)&&!!value.input&&typeof value.input==='object'&&
   Object.keys(value.input).length===5&&validStockTransferInput(value.input);
}

export function nativeStockTransferEnvironment(api:string,identity:string){
 // The app may switch between approved service origins. Encode both without
 // delimiters that could alias two different pairs; SecureStore permits dots.
 return [api,identity].map(raw=>Array.from(new URL(raw).origin,c=>c.charCodeAt(0).toString(16).padStart(4,'0')).join('')).join('_');
}

// Storage provides recovery only. The inventory owner authorizes every POST.
export function stockTransferSlot(scope:string,stockId:string,storage:StockTransferStorage,environment?:string){
 const root='bthwani.merchant.stock-transfer.v1.';
 const key=environment?`${root}native.${environment}.${scope}.${stockId}`:`${root}${scope}.${stockId}`;
 function read():PendingStockTransfer|'unavailable'|null{
  try{
   const raw=storage.read(key);
   if(raw===null)return null;
   const value=JSON.parse(raw) as PendingStockTransfer;
   return valid(value)?value:'unavailable';
  }catch{return 'unavailable'}
 }
 function write(value:PendingStockTransfer){
  try{
   if(!valid(value))return false;
   storage.write(key,JSON.stringify(value));return true;
  }catch{return false}
 }
 function remove(requestId:string){
  const saved=read();
  if(!saved||saved==='unavailable'||saved.input.requestId!==requestId)return;
  // A failed cleanup leaves only a safe exact retry, never a different command.
  try{storage.clear(key)}catch{}
 }
 return {read,write,remove};
}
