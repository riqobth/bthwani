import type {StoreDiscoveryLocation,StoreDiscoveryLocationInput,StoreDiscoveryPoint} from './contracts';
import {ServiceError} from '../../service-error';
import {record,trimmedText} from '../../validation/primitives';

export function isStoreDiscoveryPoint(value:unknown):value is StoreDiscoveryPoint{
 return record(value)&&!Array.isArray(value)&&Object.keys(value).length===2&&
  typeof value.latitude==='number'&&Number.isFinite(value.latitude)&&Math.abs(value.latitude)<=90&&
  typeof value.longitude==='number'&&Number.isFinite(value.longitude)&&Math.abs(value.longitude)<=180;
}
function revision(value:unknown,zero:boolean):value is string{
 return typeof value==='string'&&(zero&&value==='0'||/^[1-9][0-9]{0,18}$/.test(value)&&
  (value.length<19||value<='9223372036854775807'));
}
function coordinates(latitude:unknown,longitude:unknown){
 return latitude===null&&longitude===null||isStoreDiscoveryPoint({latitude,longitude});
}
export function validStoreDiscoveryLocationInput(value:StoreDiscoveryLocationInput){
 return record(value)&&Object.keys(value).length===4&&revision(value.revision,true)&&revision(value.profileRevision,false)&&
  coordinates(value.latitude,value.longitude);
}
export function parseStoreDiscoveryLocation(value:unknown):StoreDiscoveryLocation{
 const keys=record(value)&&!Array.isArray(value)?Object.keys(value):[];
 const hasPending=keys.includes('pendingLatitude')||keys.includes('pendingLongitude');
 const expectedLen=hasPending?8:6;
 if(!record(value)||Array.isArray(value)||keys.length!==expectedLen||
  !revision(value.revision,true)||!revision(value.profileRevision,false)||!coordinates(value.latitude,value.longitude))
  throw new ServiceError(503);
 if(hasPending&&!coordinates(value.pendingLatitude??null,value.pendingLongitude??null))
  throw new ServiceError(503);
 return {city:trimmedText(value.city,80,503),address:trimmedText(value.address,240,503),
  profileRevision:value.profileRevision,revision:value.revision,
  latitude:value.latitude as number|null,longitude:value.longitude as number|null,
  ...(hasPending?{pendingLatitude:(value.pendingLatitude??null) as number|null,pendingLongitude:(value.pendingLongitude??null) as number|null}:{})};
}
