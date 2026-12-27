import type {PurchaseReceiptHistoryEntry} from './contracts';
import {ServiceError} from '../../service-error';
import {record,isNonNilUuid,isIsoDate,trimmedText} from '../../validation/primitives';

function fail():never{throw new ServiceError(503)}

export function parsePurchaseReceiptHistory(value:unknown,store:number,item:number,order:string,before?:string):PurchaseReceiptHistoryEntry[]{
 if(!Array.isArray(value)||value.length>100)fail();
 const seen=new Set<string>();
 let previous:{time:number;id:string}|undefined;
 for(const row of value){
  if(!record(row)||Object.keys(row).length!==13||row.storeId!==store||row.itemId!==item||row.orderId!==order||
   !isNonNilUuid(row.requestId)||row.requestId===before||seen.has(row.requestId)||!isNonNilUuid(row.stockId)||
   typeof row.quantity!=='number'||!Number.isInteger(row.quantity)||row.quantity<1||row.quantity>2147483647||
   !(row.branchId===null||isNonNilUuid(row.branchId))||(row.branchId===null)!==(row.branchName===null)||!(row.lotCode===null||typeof row.lotCode==='string')||
   !(row.expiresOn===null||row.lotCode!==null&&isIsoDate(row.expiresOn))||
   typeof row.recordedAt!=='string'||!Number.isFinite(Date.parse(row.recordedAt)))fail();
  trimmedText(row.reference,120,503);trimmedText(row.unit,40,503);
  if(row.branchName!==null)trimmedText(row.branchName,100,503);
  if(row.lotCode!==null)trimmedText(row.lotCode,80,503);
  const time=Date.parse(row.recordedAt);
  // PostgreSQL timestamps can differ below the millisecond; the server owns their ordering.
  if(previous&&time>previous.time)fail();
  previous={time,id:row.requestId};seen.add(row.requestId);
 }
 return value as PurchaseReceiptHistoryEntry[];
}
