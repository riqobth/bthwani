import type {Order} from './contracts';
import type {LedgerEntrySummary} from '../finance/contracts';

export function matchesOrderHold(
 order:Pick<Order,'id'|'totalMinor'|'currency'|'paymentSplit'>,entry:LedgerEntrySummary|undefined,
):boolean {
 const split=order.paymentSplit;
 if(split&&(split.currency!==order.currency||split.state!=='unpaid'||
  !Number.isSafeInteger(split.walletMinor)||split.walletMinor<=0||
  !Number.isSafeInteger(split.cashMinor)||split.cashMinor<=0||
  split.walletMinor+split.cashMinor!==order.totalMinor))return false;
 return !!entry&&Number.isSafeInteger(entry.entryId)&&entry.entryId>0&&
  entry.referenceType==='order_hold'&&entry.referenceId===order.id&&
  entry.currency===order.currency&&entry.amountMinor===(split?.walletMinor??order.totalMinor);
}
