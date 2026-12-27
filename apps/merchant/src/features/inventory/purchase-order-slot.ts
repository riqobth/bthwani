import type { PurchaseCommand } from './contracts';
import { validRejectionInput, validPurchaseOrderInput, validStockReceiptInput, validPurchaseLotInput, validSupplierInput } from '@bthwani/api-client';
import { createCommandSlot } from '../command-slot';
import type { CommandStorage } from '../command-slot';
const uuid=(v:unknown)=>typeof v==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v)&&v!=='00000000-0000-0000-0000-000000000000';
function valid(v:PurchaseCommand):boolean{
 if(!v||typeof v!=='object'||!Number.isSafeInteger(v.storeId)||v.storeId<1||!Number.isSafeInteger(v.itemId)||v.itemId<1||!uuid(v.stockId))return false;
 if(v.kind==='create')return Object.keys(v).length===5&&validPurchaseOrderInput(v.input)&&
  (v.input.reviewedStockId===undefined||v.input.reviewedStockId===v.stockId);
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
export function purchaseOrderSlot(scope:string,stockId:string,storage:CommandStorage,environment?:string){
 return createCommandSlot<PurchaseCommand>({
  prefix:'bthwani.merchant.purchase-order.v1.',
  scope,
  entityKey:stockId,
  storage,
  environment,
  validate:(v):v is PurchaseCommand=>valid(v as PurchaseCommand)&&(v as PurchaseCommand).stockId===stockId,
  requestId:v=>v.input.requestId,
 });
}
