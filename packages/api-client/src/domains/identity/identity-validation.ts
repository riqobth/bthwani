import type {AccountProfile,CaptainAccount,MerchantAccount} from './contracts';
import { ServiceError } from '../../service-error';
import { record,storeId } from '../../validation/primitives';

export const merchantStates=new Set(['pending','active','suspended']);
export function parseMerchantAccount(value:unknown):MerchantAccount{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==3||
  !storeId(value.id)||!storeId(value.personId)||
  typeof value.state!=='string'||!merchantStates.has(value.state))throw new ServiceError(503);
 return {id:value.id,personId:value.personId,state:value.state as MerchantAccount['state']};
}
export function parseMerchantAccounts(value:unknown):MerchantAccount[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseMerchantAccount);
 if(new Set(rows.map(m=>m.id)).size!==rows.length||new Set(rows.map(m=>m.personId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
export function parseCaptainAccount(value:unknown):CaptainAccount{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==4||
  !storeId(value.personId)||typeof value.active!=='boolean'||
  !['delivery','passenger','unassigned'].includes(String(value.service))||
  !['none','delivery','passenger'].includes(String(value.requestedService)))throw new ServiceError(503);
 return {personId:value.personId,active:value.active,service:value.service as CaptainAccount['service'],requestedService:value.requestedService as CaptainAccount['requestedService']};
}
export function parseCaptainAccounts(value:unknown):CaptainAccount[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseCaptainAccount);
 if(new Set(rows.map(c=>c.personId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
const accountMerchantStates=new Set(['none','pending','active','suspended']);
const accountCaptainStates=new Set(['none','pending','active','inactive']);
export function parseAccountProfile(value:unknown):AccountProfile{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==4||
  !storeId(value.personId)||
  typeof value.merchantState!=='string'||!accountMerchantStates.has(value.merchantState)||
  typeof value.captainState!=='string'||!accountCaptainStates.has(value.captainState)||
  typeof value.isOperator!=='boolean')throw new ServiceError(503);
 return {
  personId:value.personId,
  merchantState:value.merchantState as AccountProfile['merchantState'],
  captainState:value.captainState as AccountProfile['captainState'],
  isOperator:value.isOperator
 };
}

import type {Session} from './contracts';
import { validToken } from '../../validation/primitives';

export function nativeSessionFromToken(token:unknown):Extract<Session,{mode:'native'}>|null{
 return validToken(token)?{mode:'native',token}:null;
}
