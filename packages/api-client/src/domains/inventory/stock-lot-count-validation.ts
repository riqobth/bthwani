import type {StockLotCountInput,StockLotCountPage,StockLotCountReceipt} from './contracts';
import {ServiceError} from '../../service-error';
import {isNonNilUuid,isIsoDate,record,storeId,validDraftText} from '../../validation/primitives';
import {validStockMovementCursor,validCountReason,validCountEvidence} from './stock-validation';

const quantity=(v:unknown):v is number=>typeof v==='number'&&Number.isInteger(v)&&v>=0&&v<=2147483647;
const held=(v:unknown):v is string=>typeof v==='string'&&/^(0|[1-9][0-9]{0,18})$/.test(v)&&BigInt(v)<=9223372036854775807n;
const text=(v:unknown,max:number):v is string=>typeof v==='string'&&v.length>0&&Array.from(v).length<=max&&validDraftText(v);
function fail():never{throw new ServiceError(503)}
export function validStockLotCountInput(v:unknown):v is StockLotCountInput{
 return record(v)&&Object.keys(v).every(k=>['requestId','expectedMovement','lotId','physicalQty','reason'].includes(k))&&
  (v.reason===undefined||validCountReason(v.reason))&&isNonNilUuid(v.requestId)&&validStockMovementCursor(v.expectedMovement)&&
  (v.lotId===null||isNonNilUuid(v.lotId))&&quantity(v.physicalQty);
}
export function parseStockLotCountPage(v:unknown,stock:string,after?:string):StockLotCountPage{
 if(!record(v)||Object.keys(v).length!==8||v.stockId!==stock||!text(v.unit,40)||
  (v.branchId!==null&&!isNonNilUuid(v.branchId))||!validStockMovementCursor(v.expectedMovement)||typeof v.blocked!=='boolean'||
  !record(v.untracked)||!quantity(v.untracked.available)||!held(v.untracked.held)||
  !Array.isArray(v.lots)||v.lots.length>100||(v.next!==null&&!isNonNilUuid(v.next)))fail();
 let previous=after??'';
 for(const lot of v.lots){
  if(!record(lot)||Object.keys(lot).length!==6||!isNonNilUuid(lot.lotId)||lot.lotId<=previous||
   !text(lot.code,80)||lot.unit!==v.unit||(lot.expiresOn!==null&&!isIsoDate(lot.expiresOn))||
   !quantity(lot.available)||!held(lot.held))fail();
  previous=lot.lotId;
 }
 if(v.next!==null&&(v.lots.length!==100||v.next!==previous))fail();
 return v as unknown as StockLotCountPage;
}
export function parseStockLotCountReceipt(v:unknown,store:number,item:number,stock:string,input:StockLotCountInput):StockLotCountReceipt{
 if(!record(v)||Object.keys(v).some(k=>!['requestId','storeId','itemId','stockId','expectedMovement','lotId','physicalQty','held','availableBefore','availableAfter','unit','reason','differenceQty','approvedBy'].includes(k))||v.storeId!==store||v.itemId!==item||v.stockId!==stock||
  v.requestId!==input.requestId||v.expectedMovement!==input.expectedMovement||v.lotId!==input.lotId||
  v.physicalQty!==input.physicalQty||!quantity(v.held)||!quantity(v.availableBefore)||!quantity(v.availableAfter)||
  v.availableAfter+v.held!==input.physicalQty||!validCountEvidence(v,v.held)||v.reason!==input.reason||!text(v.unit,40)||!storeId(v.storeId)||!storeId(v.itemId))fail();
 return v as unknown as StockLotCountReceipt;
}
