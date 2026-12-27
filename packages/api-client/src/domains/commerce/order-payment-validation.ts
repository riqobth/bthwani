import type {Order} from './contracts';
import { ServiceError } from '../../service-error';
import { nonnegativeMinor, record } from '../../validation/primitives';

export function parseOrderTenderSplit(value:unknown,total:unknown,currency:unknown):NonNullable<Order['paymentSplit']>{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==4||
  !nonnegativeMinor(value.walletMinor)||value.walletMinor<1||!nonnegativeMinor(value.cashMinor)||value.cashMinor<1||
  !nonnegativeMinor(total)||value.walletMinor>=total||value.cashMinor!==total-value.walletMinor||
  value.currency!==currency||typeof currency!=='string'||!/^[A-Z]{3}$/.test(currency)||
  !['unpaid','wallet_held','cash_collected','settled','released'].includes(String(value.state)))throw new ServiceError(503);
 return {walletMinor:value.walletMinor,cashMinor:value.cashMinor,currency,state:value.state as NonNullable<Order['paymentSplit']>['state']};
}
