import type {components} from '../generated/api.generated';
import {ServiceError} from '../service-error';
import {isTimestamp,record,storeId} from './primitives';

export type OperatorExpiredOfferAttention=components['schemas']['OperatorExpiredOfferAttention'];

function timestampParts(value:unknown):[number,number]|null {
 if(!isTimestamp(value))return null;
 const match=/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.(\d{1,9}))?(?:Z|[+-]\d\d:\d\d)$/.exec(value);
 if(!match)return null;
 return [Date.parse(value),Number((match[1]??'').padEnd(9,'0').slice(3))];
}

export function parseOperatorExpiredOfferAttention(value:unknown):OperatorExpiredOfferAttention {
 if(!record(value)||Object.keys(value).length!==3||!timestampParts(value.asOf)||
  typeof value.more!=='boolean'||!Array.isArray(value.items)||value.items.length>5||
  value.more&&value.items.length!==5)throw new ServiceError(503);
 const seen=new Set<number>();
 let previous:[number,number]|null=null,previousId=0;
 for(const row of value.items){
  if(!record(row)||Object.keys(row).length!==4||!storeId(row.id)||!storeId(row.storeId)||
   typeof row.storeName!=='string'||!row.storeName.trim()||seen.has(row.id))throw new ServiceError(503);
  const stamp=timestampParts(row.createdAt);
  if(!stamp||previous&&(stamp[0]<previous[0]||stamp[0]===previous[0]&&
   (stamp[1]<previous[1]||stamp[1]===previous[1]&&row.id<=previousId)))throw new ServiceError(503);
  seen.add(row.id);
  previous=stamp;
  previousId=row.id;
 }
 return value as OperatorExpiredOfferAttention;
}
