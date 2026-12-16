import { ServiceError } from '../service-error';
import type { Store,DraftProfile,PublishedStore,StoreAvailability,StoreSubmission } from '../contracts';
import { record,storeId,validDraftText,trimmedText,optionalTrimmedText } from './primitives';

export function parseStore(v:unknown):Store{
 if(!record(v)||Array.isArray(v)||!storeId(v.id)||typeof v.name!=='string'||v.name.length===0||Object.keys(v).some(k=>k!=='id'&&k!=='name'))throw new ServiceError(503);
 return {id:v.id,name:v.name};
}
export function parseStores(v:unknown):Store[]{
 if(!Array.isArray(v))throw new ServiceError(503);
 const stores=v.map(parseStore);
 if(new Set(stores.map(s=>s.id)).size!==stores.length)throw new ServiceError(503);
 return stores;
}
export function parseProfile(value:unknown):DraftProfile{
 if(!record(value)||Object.keys(value).length!==6||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision)||
  (value.stage!=='draft'&&value.stage!=='submitted'&&value.stage!=='published'))throw new ServiceError(503);
 // Match Go TrimSpace. ECMAScript trim also strips U+FEFF from saved names.
 function field(v:unknown,max:number,required:boolean){
  if(typeof v!=='string'||(required&&!v)||/^\p{White_Space}|\p{White_Space}$/u.test(v)||Array.from(v).length>max||!validDraftText(v))throw new ServiceError(503);
  return v;
 }
 const complete=value.stage==='submitted'||value.stage==='published';
 return {name:field(value.name,100,true),city:field(value.city,80,complete),
  address:field(value.address,240,complete),activity:field(value.activity,80,complete),
  stage:value.stage,revision:value.revision};
}
export function parseStoreSubmission(value:unknown):StoreSubmission{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==8||!storeId(value.id)||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision)||
  (value.stage!=='draft'&&value.stage!=='submitted'&&value.stage!=='published'))throw new ServiceError(503);
 const complete=value.stage==='submitted'||value.stage==='published';
 return {
  id:value.id,
  name:optionalTrimmedText(value.name,100,true,503),
  city:optionalTrimmedText(value.city,80,complete,503),
  address:optionalTrimmedText(value.address,240,complete,503),
  activity:optionalTrimmedText(value.activity,80,complete,503),
  stage:value.stage,
  revision:value.revision,
  reviewNote:optionalTrimmedText(value.reviewNote,240,false,503)
 };
}
export function parseStoreSubmissions(value:unknown):StoreSubmission[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseStoreSubmission);
 if(new Set(rows.map(s=>s.id)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
export function parsePublished(value:unknown):PublishedStore{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==9||!storeId(value.id)||
  typeof value.acceptingOrders!=='boolean'||typeof value.pickupEnabled!=='boolean'||typeof value.deliveryEnabled!=='boolean'||
  (!value.pickupEnabled&&!value.deliveryEnabled))throw new ServiceError(503);
 const pauseReason=optionalTrimmedText(value.pauseReason,200,false,503);
 if(value.acceptingOrders&&pauseReason!=='')throw new ServiceError(503);
 return {id:value.id,name:trimmedText(value.name,100,503),address:trimmedText(value.address,240,503),
  activity:trimmedText(value.activity,80,503),city:trimmedText(value.city,80,503),
  acceptingOrders:value.acceptingOrders,pauseReason,
  pickupEnabled:value.pickupEnabled,deliveryEnabled:value.deliveryEnabled};
}
export function parseStoreAvailability(value:unknown):StoreAvailability{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==5||typeof value.acceptingOrders!=='boolean'||
  typeof value.pickupEnabled!=='boolean'||typeof value.deliveryEnabled!=='boolean'||
  (!value.pickupEnabled&&!value.deliveryEnabled)||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision))throw new ServiceError(503);
 const pauseReason=optionalTrimmedText(value.pauseReason,200,false,503);
 if(value.acceptingOrders&&pauseReason!=='')throw new ServiceError(503);
 return {acceptingOrders:value.acceptingOrders,pauseReason,pickupEnabled:value.pickupEnabled,
  deliveryEnabled:value.deliveryEnabled,revision:value.revision};
}
