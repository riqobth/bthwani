import type {AddressArrivalBell} from './contracts';
import { ServiceError } from '../../service-error';
import { record } from '../../validation/primitives';

export function parseAddressBell(value:unknown,status:number):AddressArrivalBell {
 if(!record(value)||Object.keys(value).length!==4||
  (value.mode!=='sound'&&value.mode!=='vibrate'&&value.mode!=='silent')||
  typeof value.revision!=='string'||!/^(0|[1-9][0-9]{0,18})$/.test(value.revision)||
  BigInt(value.revision)>9223372036854775807n)throw new ServiceError(status);
 const start=value.quietStartMinute,end=value.quietEndMinute;
 if(!(start===null&&end===null) &&
  (typeof start!=='number'||!Number.isInteger(start)||start<0||start>1439||
   typeof end!=='number'||!Number.isInteger(end)||end<0||end>1439||start===end))throw new ServiceError(status);
 return {mode:value.mode,quietStartMinute:start as number|null,quietEndMinute:end as number|null,revision:value.revision};
}
