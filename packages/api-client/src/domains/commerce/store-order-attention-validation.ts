import type {StoreOrderAttention,StoreOrderAttentionReason} from './contracts';
import {ServiceError} from '../../service-error';
import {isTimestamp,record,storeId} from '../../validation/primitives';

const reasons:readonly StoreOrderAttentionReason[]=['accept','custody','report','inspect','prepare','pickup','dispatch'];

export function parseStoreOrderAttention(value:unknown,id:number):StoreOrderAttention {
 if(!record(value)||Object.keys(value).length!==4||value.storeId!==id||!storeId(value.storeId)||
  !isTimestamp(value.asOf)||typeof value.more!=='boolean'||!Array.isArray(value.items)||
  value.items.length>5||value.more&&value.items.length!==5)throw new ServiceError(503);
 const seen=new Set<number>();
 let previousPriority=-1,previousId=0;
 for(const item of value.items){
  if(!record(item)||Object.keys(item).length!==2||!storeId(item.orderId)||seen.has(item.orderId)||
   typeof item.reason!=='string')throw new ServiceError(503);
  const priority=reasons.indexOf(item.reason as StoreOrderAttentionReason);
  if(priority<0||priority<previousPriority||priority===previousPriority&&item.orderId<=previousId)throw new ServiceError(503);
  seen.add(item.orderId);
  previousPriority=priority;
  previousId=item.orderId;
 }
 return value as StoreOrderAttention;
}
