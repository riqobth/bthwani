import type {ClientContext} from '../client-context';
import type {Session,PurchaseLot,PurchaseLotInput} from '../contracts';
import {ServiceError} from '../service-error';
import {isNonNilUuid,record,storeId,validDraftText} from '../validation/primitives';
import {parseStockReceipt,validStockReceiptInput} from '../validation/stock';

function date(v:unknown):v is string{
 if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v)||v<'1900-01-01'||v>'2090-12-31')return false;
 const d=new Date(v+'T00:00:00Z');return Number.isFinite(d.getTime())&&d.toISOString().slice(0,10)===v;
}
function code(v:unknown):v is string{
 return typeof v==='string'&&!!v&&v.trim()===v&&Array.from(v).length<=80&&validDraftText(v);
}
export function validPurchaseLotInput(v:unknown):v is PurchaseLotInput{
 if(!record(v)||!code(v.lotCode)||(v.expiresOn!==undefined&&!date(v.expiresOn)))return false;
 const {lotCode,expiresOn,...receipt}=v;
 return validStockReceiptInput(receipt);
}
function parse(v:unknown,item?:number):PurchaseLot{
 if(!record(v)||!isNonNilUuid(v.requestId)||!isNonNilUuid(v.orderId)||!isNonNilUuid(v.stockId)||!storeId(v.itemId)||(item!==undefined&&v.itemId!==item)||
  !code(v.lotCode)||(v.expiresOn!==null&&!date(v.expiresOn))||(v.branchId!==null&&!isNonNilUuid(v.branchId))||
  !storeId(v.quantity)||typeof v.reference!=='string'||!v.reference||!validDraftText(v.reference)||Array.from(v.reference).length>120||
  typeof v.recordedAt!=='string'||!Number.isFinite(Date.parse(v.recordedAt)))throw new ServiceError(503);
 return v as PurchaseLot;
}
export function purchaseLotOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  searchPurchaseLots:(s:Session,id:number,lotCode:string,before?:string)=>bounded(async signal=>{
   if(!storeId(id)||!code(lotCode)||(before!==undefined&&!isNonNilUuid(before)))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/purchase-lots/search',{signal,headers:headers(s),params:{path:{id},query:{lotCode,before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>100)throw new ServiceError(503);
   const rows=r.data.map(v=>parse(v));
   if(new Set(rows.map(v=>v.requestId)).size!==rows.length||rows.some(v=>v.requestId===before||v.lotCode!==lotCode))throw new ServiceError(503);
   return rows;
  }),
  purchaseLots:(s:Session,id:number,item:number,before?:string)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(item)||(before!==undefined&&!isNonNilUuid(before)))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/items/{itemId}/stock/purchase-lots',{signal,headers:headers(s),params:{path:{id,itemId:item},query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>100)throw new ServiceError(503);
   const rows=r.data.map(v=>parse(v,item));
   if(new Set(rows.map(v=>v.requestId)).size!==rows.length||rows.some(v=>v.requestId===before))throw new ServiceError(503);
   return rows;
  }),
  receivePurchaseLot:(s:Session,id:number,item:number,order:string,body:PurchaseLotInput)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(item)||!isNonNilUuid(order)||!validPurchaseLotInput(body))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/items/{itemId}/purchase-orders/{orderId}/lot-receipts',{
    signal,headers:writeHeaders(s),params:{path:{id,itemId:item,orderId:order}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!record(r.data))throw new ServiceError(503);
   const lot=parse(r.data.lot,item),receipt=parseStockReceipt(r.data.receipt);
   if(lot.requestId!==body.requestId||lot.orderId!==order||lot.stockId!==body.stockId||lot.lotCode!==body.lotCode||
    lot.expiresOn!==(body.expiresOn??null)||lot.branchId!==(body.branchId??null)||lot.quantity!==body.quantity||
    lot.reference!==body.reference||receipt.storeId!==id||receipt.itemId!==item||receipt.requestId!==body.requestId||
    receipt.stockId!==body.stockId||receipt.quantity!==body.quantity||receipt.reference!==body.reference||receipt.branchId!==body.branchId)
    throw new ServiceError(503);
   return receipt;
  })
 };
}
