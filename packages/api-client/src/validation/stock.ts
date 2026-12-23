import type { StockDetail, StockMovementPage, StockReservationPage, StockLocationBalances, StockTransferInput, StockTransferReceipt,StockCountInput,StockCountReceipt,StockReceiptInput,StockReceipt } from '../contracts';
import { ServiceError } from '../service-error';
import { record,storeId,isNonNilUuid,trimmedText,validDraftText } from './primitives';

const qty=(v:unknown):v is number=>typeof v==='number'&&Number.isInteger(v)&&v>=0&&v<=2147483647;
const positive=(v:unknown):v is number=>qty(v)&&v>0;
const date=(v:unknown)=>typeof v==='string'&&Number.isFinite(Date.parse(v));
const digit=(v:unknown)=>typeof v==='string'&&/^(0|[1-9][0-9]*)$/.test(v);
const unit=(v:unknown)=>trimmedText(v,40,503);
function fail():never{throw new ServiceError(503)}
function reference(v:unknown):v is string{
 return typeof v==='string'&&v.length>0&&Array.from(v).length<=120&&v.trim()===v&&
  Array.from(v).every(c=>{const n=c.codePointAt(0)??0;return n>=32&&!(n>=127&&n<=159)&&n!==65533});
}
export function validStockReceiptInput(value:unknown):value is StockReceiptInput{
 return record(value)&&(Object.keys(value).length===4&&value.branchId===undefined||
  Object.keys(value).length===5&&isNonNilUuid(value.branchId))&&isNonNilUuid(value.requestId)&&isNonNilUuid(value.stockId)&&
  positive(value.quantity)&&reference(value.reference);
}
export function parseStockReceipt(value:unknown):StockReceipt{
 if(!record(value)||!(Object.keys(value).length===9&&value.branchId===undefined&&value.locationStockId===undefined||
   Object.keys(value).length===11&&isNonNilUuid(value.branchId)&&isNonNilUuid(value.locationStockId)&&value.locationStockId!==value.stockId)||
  !isNonNilUuid(value.requestId)||!isNonNilUuid(value.stockId)||
  !storeId(value.storeId)||!storeId(value.itemId)||!positive(value.quantity)||!reference(value.reference)||
  !qty(value.availableBefore)||!qty(value.availableAfter)||value.availableAfter-value.availableBefore!==value.quantity)fail();
 unit(value.unit);
 return value as unknown as StockReceipt;
}
export function parseStockDetail(value:unknown):StockDetail{
 if(!record(value)||Object.keys(value).length!==11||!storeId(value.storeId)||!storeId(value.itemId)||
  !isNonNilUuid(value.stockId)||!isNonNilUuid(value.skuId)||!qty(value.availableQty)||!digit(value.heldQty)||
  typeof value.moreReservations!=='boolean'||typeof value.moreMovements!=='boolean'||
  !Array.isArray(value.recentReservations)||value.recentReservations.length>20||
  !Array.isArray(value.recentMovements)||value.recentMovements.length>20)fail();
 unit(value.unit);
 validateReservations(value.recentReservations);
 validateMovements(value.recentMovements);
 // Each field and bounded row validated above before the generated wire type is used.
 return value as unknown as StockDetail;
}


export function validStockMovementCursor(value:unknown):value is string{
 return typeof value==='string'&&/^[1-9][0-9]{0,18}$/.test(value)&&
  (value.length<19||value<='9223372036854775807');
}

export function validStockCountInput(value:unknown):value is StockCountInput{
 return record(value)&&Object.keys(value).every(k=>['requestId','stockId','expectedMovement','physicalQty','branchId','reason'].includes(k))&&
  (value.branchId===undefined||isNonNilUuid(value.branchId))&&(value.reason===undefined||validCountReason(value.reason))&&isNonNilUuid(value.requestId)&&isNonNilUuid(value.stockId)&&
  validStockMovementCursor(value.expectedMovement)&&qty(value.physicalQty);
}
export function validCountReason(v:unknown):v is string{
 return typeof v==='string'&&v.length>0&&Array.from(v).length<=240&&v.trim()===v&&validDraftText(v);
}
export function validCountEvidence(v:Record<string,unknown>,held:number):boolean{
 if(v.reason===undefined&&v.differenceQty===undefined&&v.approvedBy===undefined)return true;
 return validCountReason(v.reason)&&typeof v.approvedBy==='string'&&/^[1-9][0-9]{0,18}$/.test(v.approvedBy)&&
  v.differenceQty===String(Number(v.physicalQty)-Number(v.availableBefore)-held);
}
export function parseStockCountReceipt(value:unknown):StockCountReceipt{
 if(!record(value)||Object.keys(value).some(k=>!['requestId','stockId','storeId','itemId','expectedMovement','unit','physicalQty','heldQty','availableBefore','availableAfter','branchId','reason','differenceQty','approvedBy'].includes(k))||
  !(value.branchId===undefined||isNonNilUuid(value.branchId))||!isNonNilUuid(value.requestId)||!isNonNilUuid(value.stockId)||
  !storeId(value.storeId)||!storeId(value.itemId)||!validStockMovementCursor(value.expectedMovement)||
  !qty(value.physicalQty)||!qty(value.heldQty)||!qty(value.availableBefore)||!qty(value.availableAfter)||!validCountEvidence(value,value.heldQty)||
  value.heldQty+value.availableAfter!==value.physicalQty)fail();
 unit(value.unit);
 return value as unknown as StockCountReceipt;
}

function validateMovements(rows:unknown[],before?:string){
 let previous=before;
 for(const row of rows){
  if(!record(row)||Object.keys(row).length!==10||!validStockMovementCursor(row.id)||
   !(row.orderId===null||storeId(row.orderId))||(typeof row.kind!=='string'||!['opening','recount','unit_recount','reserve','release','consume','transfer_in','transfer_out','receive'].includes(row.kind))||
   (typeof row.origin!=='string'||!['legacy_baseline','native'].includes(row.origin))||!qty(row.availableAfter)||
   !(row.availableBefore===null||qty(row.availableBefore))||!(row.quantity===null||positive(row.quantity))||!date(row.recordedAt))fail();
  unit(row.unit);if(row.previousUnit!==null)unit(row.previousUnit);
  const opening=row.kind==='opening',orderEffect=['reserve','release','consume'].includes(String(row.kind));
  const transfer=row.kind==='transfer_in'||row.kind==='transfer_out'||row.kind==='receive';
  if(opening!==(row.availableBefore===null)||opening!==(row.previousUnit===null)||
   orderEffect!==(row.orderId!==null)||(orderEffect||transfer)!==(row.quantity!==null)||
   row.origin==='legacy_baseline'&&!opening)fail();
  // Preserve the movement owner's exact unit and balance invariants on readback.
  if(!opening){
   if(!qty(row.availableBefore)||(row.kind==='unit_recount')!==(row.previousUnit!==row.unit))fail();
   if(orderEffect||transfer){
    if(!positive(row.quantity))fail();
    if((row.kind==='reserve'||row.kind==='transfer_out')&&row.availableBefore-row.availableAfter!==row.quantity||
     (row.kind==='release'||row.kind==='transfer_in'||row.kind==='receive')&&row.availableAfter-row.availableBefore!==row.quantity||
     row.kind==='consume'&&row.availableAfter!==row.availableBefore)fail();
   }
  }
  if(previous!==undefined&&BigInt(row.id)>=BigInt(previous))fail();
  previous=row.id;
 }
}

export function parseStockMovementPage(value:unknown,before:string):StockMovementPage{
 if(!record(value)||Object.keys(value).length!==5||!storeId(value.storeId)||!storeId(value.itemId)||
  !isNonNilUuid(value.stockId)||typeof value.more!=='boolean'||!Array.isArray(value.movements)||
  value.movements.length>20||value.more&&value.movements.length!==20)fail();
 validateMovements(value.movements,before);
 return value as unknown as StockMovementPage;
}

function validateReservations(reservations:unknown[],before?:number){
 const orders=new Set<number>(before===undefined?[]:[before]);
 for(const row of reservations){
  if(!record(row)||Object.keys(row).length!==7||!storeId(row.orderId)||orders.has(row.orderId)||
   !positive(row.quantity)||(typeof row.state!=='string'||!['held','released','consumed'].includes(row.state))||
   (typeof row.origin!=='string'||!['legacy_snapshot','native'].includes(row.origin))||!date(row.recordedAt)||
   !(row.resolvedAt===null||date(row.resolvedAt))||row.state==='held'&&row.resolvedAt!==null||
   row.origin==='native'&&row.state!=='held'&&row.resolvedAt===null)fail();
  unit(row.unit);orders.add(row.orderId);
 }
}

export function parseStockReservationPage(value:unknown,before:number):StockReservationPage{
 if(!record(value)||Object.keys(value).length!==5||!storeId(value.storeId)||!storeId(value.itemId)||
  !isNonNilUuid(value.stockId)||typeof value.more!=='boolean'||!Array.isArray(value.reservations)||
  value.reservations.length>20||value.more&&value.reservations.length!==20)fail();
 validateReservations(value.reservations,before);
 return value as unknown as StockReservationPage;
}


const direction=(v:unknown)=>v==='to_branch'||v==='from_branch';
export function validStockTransferInput(value:StockTransferInput){
 return isNonNilUuid(value.branchId)&&isNonNilUuid(value.requestId)&&direction(value.direction)&&
  positive(value.quantity)&&validStockMovementCursor(value.revision);
}
export function parseStockTransferReceipt(value:unknown):StockTransferReceipt{
 if(!record(value)||Object.keys(value).length!==12||!storeId(value.storeId)||!storeId(value.itemId)||
  !isNonNilUuid(value.stockId)||!isNonNilUuid(value.requestId)||!isNonNilUuid(value.branchId)||
  !direction(value.direction)||!positive(value.quantity)||!qty(value.availableAfter)||
  !qty(value.branchAvailableAfter)||!validStockMovementCursor(value.revision))fail();
 unit(value.unit);trimmedText(value.branchName,100,503);
 return value as unknown as StockTransferReceipt;
}
export function parseStockLocationBalances(value:unknown):StockLocationBalances{
 if(!record(value)||Object.keys(value).length!==8||!storeId(value.storeId)||!storeId(value.itemId)||
  !isNonNilUuid(value.stockId)||!qty(value.availableQty)||!validStockMovementCursor(value.revision)||
  !Array.isArray(value.branches)||value.branches.length>30)fail();
 unit(value.unit);
 const ids=new Set<string>();
 for(const row of value.branches){
  if(!record(row)||!(Object.keys(row).length===4&&row.heldQty===undefined&&row.countBasis===undefined||
    Object.keys(row).length===5&&digit(row.heldQty)&&row.countBasis===undefined||
    Object.keys(row).length===6&&digit(row.heldQty)&&(row.countBasis===null||record(row.countBasis)&&Object.keys(row.countBasis).length===2&&
      isNonNilUuid(row.countBasis.stockId)&&validStockMovementCursor(row.countBasis.expectedMovement)))||!isNonNilUuid(row.id)||ids.has(row.id)||
    typeof row.enabled!=='boolean'||!qty(row.availableQty))fail();
  trimmedText(row.name,100,503);ids.add(row.id);
 }
 if(value.lastTransfer!==null){
  const last=parseStockTransferReceipt(value.lastTransfer);
  if(last.storeId!==value.storeId||last.stockId!==value.stockId||!ids.has(last.branchId))fail();
 }
 return value as unknown as StockLocationBalances;
}

export function validPurchaseOrderInput(value:unknown):value is import('../contracts').PurchaseOrderInput{
 if(!record(value)||!isNonNilUuid(value.requestId)||!positive(value.quantity)||!reference(value.supplier))return false;
 const keys=Object.keys(value);
 if(!keys.every(k=>['requestId','supplier','quantity','supplierId','reviewedStockId','reviewedUnitEpoch'].includes(k)))return false;
 if(value.supplierId!==undefined&&!isNonNilUuid(value.supplierId))return false;
 const reviewed=value.reviewedStockId!==undefined||value.reviewedUnitEpoch!==undefined;
 if(reviewed&&(!isNonNilUuid(value.supplierId)||!isNonNilUuid(value.reviewedStockId)||
  typeof value.reviewedUnitEpoch!=='string'||!/^(0|[1-9][0-9]{0,18})$/.test(value.reviewedUnitEpoch)||
  BigInt(value.reviewedUnitEpoch)>9223372036854775807n))return false;
 return keys.length===(reviewed?6:value.supplierId!==undefined?4:3);
}
export function parsePurchaseOrder(value:unknown):import('../contracts').PurchaseOrder{
 if(!record(value)||!(Object.keys(value).length===8&&value.supplierId===undefined||Object.keys(value).length===9&&isNonNilUuid(value.supplierId))||!isNonNilUuid(value.id)||!isNonNilUuid(value.requestId)||
  !isNonNilUuid(value.stockId)||!storeId(value.storeId)||!storeId(value.itemId)||!positive(value.quantity)||!reference(value.supplier))fail();
 unit(value.unit);
 return value as unknown as import('../contracts').PurchaseOrder;
}
export function parsePurchaseOrders(value:unknown):import('../contracts').PurchaseOrderProgress[]{
 if(!Array.isArray(value)||value.length>100)fail();
 return value.map(row=>{
  if(!record(row)||!qty(row.received)||!qty(row.cancelled))fail();
  const {received,cancelled,...rest}=row;
  const order=parsePurchaseOrder(rest);
  if(received+cancelled>order.quantity)fail();
  return {...order,received,cancelled};
 });
}

export function validStockShipmentInput(v:unknown):v is import('../contracts').StockShipmentInput{
 if(!record(v)||!isNonNilUuid(v.requestId)||!positive(v.quantity)||!reference(v.reference))return false;
 if(v.action==='dispatch')return Object.keys(v).length===6&&isNonNilUuid(v.stockId)&&isNonNilUuid(v.branchId)&&v.shipmentId===undefined&&v.lotId===undefined&&v.untracked===undefined;
 if(v.action!=='receive'&&v.action!=='return'&&v.action!=='loss'||!isNonNilUuid(v.shipmentId))return false;
 const keys=Object.keys(v);
 return keys.every(k=>['requestId','action','quantity','reference','shipmentId','lotId','untracked'].includes(k))&&
  (keys.length===5&&v.lotId===undefined&&v.untracked===undefined||
   keys.length===6&&(isNonNilUuid(v.lotId)&&v.untracked===undefined||v.untracked===true&&v.lotId===undefined));
}
export function parseStockShipment(v:unknown):import('../contracts').StockShipment{
 if(!record(v)||Object.keys(v).length!==11||!isNonNilUuid(v.id)||!isNonNilUuid(v.stockId)||!isNonNilUuid(v.branchId)||
  !storeId(v.storeId)||!storeId(v.itemId)||!positive(v.quantity)||!qty(v.received)||!qty(v.returned)||!qty(v.lost)||
  v.received+v.returned+v.lost>v.quantity||!reference(v.reference))fail();
 unit(v.unit);
 return v as unknown as import('../contracts').StockShipment;
}
export function parseStockShipments(v:unknown):import('../contracts').StockShipment[]{
 if(!Array.isArray(v)||v.length>100)fail();
 return v.map(parseStockShipment);
}
export function parseStockShipmentEvents(v:unknown):import('../contracts').StockShipmentEvent[]{
 if(!Array.isArray(v)||v.length>100)fail();
 for(const row of v){
  if(!record(row)||!(Object.keys(row).length===5&&row.lotId===undefined&&row.untracked===undefined||
    Object.keys(row).length===6&&row.action!=='dispatch'&&(isNonNilUuid(row.lotId)&&row.untracked===undefined||row.untracked===true&&row.lotId===undefined))||!isNonNilUuid(row.requestId)||!positive(row.quantity)||
   !reference(row.reference)||(row.action!=='dispatch'&&row.action!=='receive'&&row.action!=='return'&&row.action!=='loss')||
   typeof row.recordedAt!=='string'||!Number.isFinite(Date.parse(row.recordedAt)))fail();
 }
 return v as import('../contracts').StockShipmentEvent[];
}

export function validSupplierInput(v:unknown):v is import('../contracts').SupplierInput{
 return record(v)&&Object.keys(v).length===2&&isNonNilUuid(v.requestId)&&reference(v.name);
}
export function parseSupplier(v:unknown):import('../contracts').Supplier{
 if(!record(v)||Object.keys(v).length!==6||!isNonNilUuid(v.id)||!isNonNilUuid(v.requestId)||!storeId(v.storeId)||
  !reference(v.name)||typeof v.active!=='boolean'||!validStockMovementCursor(v.revision))fail();
 return v as unknown as import('../contracts').Supplier;
}
export function parseSuppliers(v:unknown):import('../contracts').Supplier[]{
 if(!Array.isArray(v)||v.length>100)fail();
 return v.map(parseSupplier);
}
