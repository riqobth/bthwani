import type {ClientContext} from '../client-context';
import type {Session,PurchaseBatch,PurchaseBatchInput} from '../contracts';
import {ServiceError} from '../service-error';
import {isNonNilUuid,record,storeId,validDraftText} from '../validation/primitives';

const quantity=(v:unknown):v is number=>typeof v==='number'&&Number.isSafeInteger(v)&&v>=1&&v<=2147483647;
export function validPurchaseBatchInput(v:unknown):v is PurchaseBatchInput{
 if(!record(v)||Object.keys(v).length!==3||!isNonNilUuid(v.requestId)||!isNonNilUuid(v.supplierId)||
  !Array.isArray(v.lines)||v.lines.length<1||v.lines.length>50)return false;
 const ids=new Set<number>();
 return v.lines.every(l=>{
  if(!record(l)||Object.keys(l).length!==2||!storeId(l.itemId)||!quantity(l.quantity)||ids.has(l.itemId))return false;
  ids.add(l.itemId);return true;
 });
}
function parseBatch(v:unknown,id:number):PurchaseBatch{
 if(!record(v)||!isNonNilUuid(v.id)||!isNonNilUuid(v.requestId)||!isNonNilUuid(v.supplierId)||v.storeId!==id||
  typeof v.supplier!=='string'||!v.supplier||Array.from(v.supplier).length>120||!validDraftText(v.supplier)||
  !Array.isArray(v.lines)||v.lines.length<1||v.lines.length>50)throw new ServiceError(503);
 const items=new Set<number>(),orders=new Set<string>();
 for(const l of v.lines){
  if(!record(l)||!storeId(l.itemId)||!isNonNilUuid(l.orderId)||!isNonNilUuid(l.stockId)||!quantity(l.quantity)||
   typeof l.received!=='number'||!Number.isSafeInteger(l.received)||l.received<0||typeof l.cancelled!=='number'||!Number.isSafeInteger(l.cancelled)||l.cancelled<0||l.received+l.cancelled>l.quantity||
   typeof l.unit!=='string'||!l.unit||Array.from(l.unit).length>40||!validDraftText(l.unit)||
   items.has(l.itemId)||orders.has(l.orderId))throw new ServiceError(503);
  items.add(l.itemId);orders.add(l.orderId);
 }
 return v as PurchaseBatch;
}
export function purchaseBatchOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  purchaseBatches:(s:Session,id:number,before?:string)=>bounded(async signal=>{
   if(!storeId(id)||(before!==undefined&&!isNonNilUuid(before)))throw new ServiceError(400);
   const r=await api.GET('/stores/{id}/purchase-batches',{signal,headers:headers(s),params:{path:{id},query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>50)throw new ServiceError(503);
   const rows=r.data.map(v=>parseBatch(v,id));
   if(new Set(rows.map(v=>v.id)).size!==rows.length||rows.some(v=>v.id===before))throw new ServiceError(503);
   return rows;
  }),
  createPurchaseBatch:(s:Session,id:number,body:PurchaseBatchInput)=>bounded(async signal=>{
   if(!storeId(id)||!validPurchaseBatchInput(body))throw new ServiceError(400);
   const r=await api.POST('/stores/{id}/purchase-batches',{signal,headers:writeHeaders(s),params:{path:{id}},body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const out=parseBatch(r.data,id);
   if(out.requestId!==body.requestId||out.supplierId!==body.supplierId||out.lines.length!==body.lines.length||
    out.lines.some(l=>l.received!==0||l.cancelled!==0||!body.lines.some(x=>x.itemId===l.itemId&&x.quantity===l.quantity)))throw new ServiceError(503);
   return out;
  })
 };
}
