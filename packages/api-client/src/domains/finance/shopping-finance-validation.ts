import type {components} from '../../generated/api.generated.ts';
import {ServiceError} from '../../service-error';
import {isTimestamp,nonnegativeMinor,record,storeId,validCurrencyCode} from '../../validation/primitives';

export type ShoppingFinanceEvidence=components['schemas']['ShoppingFinanceEvidence'];
export type ShoppingFinanceEvidencePage=components['schemas']['ShoppingFinanceEvidencePage'];
const fail=():never=>{throw new ServiceError(503)};
const fields=['evidenceId','requestId','groupId','itemRevision','outcome','occurredAt','quoteRevision','currency',
 'productMinor','internationalShipMinor','dutiesFeesMinor','localDeliveryMinor','purchaseAttemptId','hubReceiptId','settlementState'];
export function parseShoppingFinanceEvidence(value:unknown,before?:number,state?:'policy_required'):ShoppingFinanceEvidencePage {
 if(!record(value)||Object.keys(value).length!==2||!Array.isArray(value.items)||value.items.length>50||
  (value.next!==null&&!storeId(value.next)))return fail();
 let previous=before;
 for(const item of value.items){
  if(!record(item)||Object.keys(item).length!==fields.length||!fields.every(k=>k in item)||
   !storeId(item.evidenceId)||(previous!==undefined&&item.evidenceId>=previous)||!storeId(item.requestId)||
   ![item.groupId,item.itemRevision,item.quoteRevision,item.purchaseAttemptId,item.hubReceiptId].every(storeId)||
   !isTimestamp(item.occurredAt)||!validCurrencyCode(item.currency)||!storeId(item.productMinor)||
   ![item.internationalShipMinor,item.dutiesFeesMinor,item.localDeliveryMinor].every(nonnegativeMinor)||
   (state==='policy_required'&&item.settlementState!=='policy_required')||
   !((item.outcome==='delivered'&&['policy_required','clearing_recorded'].includes(String(item.settlementState)))||
     (item.outcome==='returned'&&item.settlementState==='not_delivered')))return fail();
  let total=item.productMinor;
  for(const amount of [item.internationalShipMinor,item.dutiesFeesMinor,item.localDeliveryMinor]){
   if(typeof amount!=='number'||!Number.isSafeInteger(total+amount))return fail();
   total+=amount;
  }
  previous=item.evidenceId;
 }
 if(value.next!==null&&(value.items.length!==50||value.next!==previous))return fail();
 return value as ShoppingFinanceEvidencePage;
}
