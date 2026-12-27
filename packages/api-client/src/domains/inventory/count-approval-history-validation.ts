import type {CountApprovalHistory} from './contracts';
import {ServiceError} from '../../service-error';
import {record,isNonNilUuid,trimmedText} from '../../validation/primitives';
import {validCountReason,validStockMovementCursor} from './stock-validation';

function fail():never{throw new ServiceError(503)}
export function parseCountApprovalHistory(value:unknown,store:number,item:number,stock:string,before?:string):CountApprovalHistory{
 if(!record(value)||Object.keys(value).length!==5||value.storeId!==store||value.itemId!==item||
  value.stockId!==stock||!isNonNilUuid(value.stockId)||!Array.isArray(value.entries)||value.entries.length>20||
  !(value.next===null||validStockMovementCursor(value.next)))fail();
 let previous=before;
 for(const row of value.entries){
  if(!record(row)||Object.keys(row).length!==12||!isNonNilUuid(row.requestId)||
   !validStockMovementCursor(row.expectedMovement)||(previous!==undefined&&BigInt(row.expectedMovement)>=BigInt(previous))||
   typeof row.physicalQty!=='number'||!Number.isInteger(row.physicalQty)||row.physicalQty<0||row.physicalQty>2147483647||
   typeof row.expectedQty!=='string'||!/^(0|[1-9][0-9]{0,9})$/.test(row.expectedQty)||BigInt(row.expectedQty)>4294967294n||
   row.differenceQty!==String(BigInt(row.physicalQty)-BigInt(row.expectedQty))||!validCountReason(row.reason)||
   !validStockMovementCursor(row.approvedBy)||typeof row.lotCount!=='boolean'||
   !(row.lotId===null||isNonNilUuid(row.lotId))||(!row.lotCount&&row.lotId!==null)||
   (row.lotId===null)!==(row.lotCode===null)||typeof row.recordedAt!=='string'||!Number.isFinite(Date.parse(row.recordedAt)))fail();
  trimmedText(row.unit,40,503);
  if(row.lotCode!==null)trimmedText(row.lotCode,80,503);
  previous=row.expectedMovement;
 }
 if(value.next!==null&&(value.entries.length!==20||value.next!==previous))fail();
 return value as unknown as CountApprovalHistory;
}
