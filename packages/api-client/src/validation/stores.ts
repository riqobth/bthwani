import type { ActiveServiceArea,DraftProfile,PublishedStore,SetStoreAvailabilityInput,Store,StoreAvailability,StoreScheduleClosureDates,StoreSubmission,WeeklyHours } from '../contracts';
import { ServiceError } from '../service-error';
import { parsePickupLocations } from './branches';
import {isStoreDiscoveryPoint} from './store-discovery-location';
import { optionalTrimmedText,record,storeId,trimmedText,validDraftText } from './primitives';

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
 if(!record(value)||Object.keys(value).length!==7||(value.categoryId!==null&&!storeId(value.categoryId))||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision)||
  (value.stage!=='draft'&&value.stage!=='submitted'&&value.stage!=='published'))throw new ServiceError(503);
 // Match Go TrimSpace. ECMAScript trim also strips U+FEFF from saved names.
 function field(v:unknown,max:number,required:boolean){
  if(typeof v!=='string'||(required&&!v)||/^\p{White_Space}|\p{White_Space}$/u.test(v)||Array.from(v).length>max||!validDraftText(v))throw new ServiceError(503);
  return v;
 }
 const complete=value.stage==='submitted'||value.stage==='published';
 return {name:field(value.name,100,true),city:field(value.city,80,complete),
  address:field(value.address,240,complete),activity:field(value.activity,80,false),
  stage:value.stage,revision:value.revision,categoryId:value.categoryId as number|null};
}
export function parseStoreSubmission(value:unknown):StoreSubmission{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==9||(value.categoryId!==null&&!storeId(value.categoryId))||!storeId(value.id)||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision)||
  (value.stage!=='draft'&&value.stage!=='submitted'&&value.stage!=='published'))throw new ServiceError(503);
 const complete=value.stage==='submitted'||value.stage==='published';
 return {
  id:value.id,
  name:optionalTrimmedText(value.name,100,true,503),
  city:optionalTrimmedText(value.city,80,complete,503),
  address:optionalTrimmedText(value.address,240,complete,503),
  activity:optionalTrimmedText(value.activity,80,false,503),
  stage:value.stage,
  revision:value.revision,
  reviewNote:optionalTrimmedText(value.reviewNote,240,false,503),categoryId:value.categoryId as number|null
 };
}
export function parseStoreSubmissions(value:unknown):StoreSubmission[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseStoreSubmission);
 if(new Set(rows.map(s=>s.id)).size!==rows.length)throw new ServiceError(503);
 return rows;
}

function clockMinutes(value: string) {
 const hours=Number(value.slice(0,2));
 const minutes=Number(value.slice(3,5));
 return hours*60+minutes;
}

export function isValidWeeklyHours(value: unknown): value is WeeklyHours {
 if(!Array.isArray(value)||value.length!==7)return false;
 const segments: {start:number;end:number}[][]=Array.from({length:7},()=>[]);
 for(let day=0;day<7;day++){
  const periods=value[day];
  if(!Array.isArray(periods)||periods.length>8)return false;
  for(const period of periods){
   if(!record(period)||Array.isArray(period)||Object.keys(period).length!==2||
    typeof period.opensAt!=='string'||typeof period.closesAt!=='string'||
    !/^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/.test(period.opensAt)||
    !/^(?:[01][0-9]|2[0-3]):[0-5][0-9]$|^24:00$/.test(period.closesAt))return false;
   const start=clockMinutes(period.opensAt);
   const end=period.closesAt==='24:00'?1440:clockMinutes(period.closesAt);
   if(start===end)return false;
   const currentDay=segments[day];
   if(!currentDay)return false;
   if(start<end)currentDay.push({start,end});
   else{
    currentDay.push({start,end:1440});
    if(end>0)segments[(day+1)%7]?.push({start:0,end});
   }
  }
 }
 return segments.every(day=>{
  day.sort((a,b)=>a.start-b.start);
  for(let index=1;index<day.length;index++){
   const previous=day[index-1];
   const current=day[index];
   if(previous&&current&&previous.end>current.start)return false;
  }
  return true;
 });
}

export function parseWeeklyHours(value:unknown):WeeklyHours{
 if(!isValidWeeklyHours(value))throw new ServiceError(503);
 return value;
}

export function isValidScheduleClosureDates(value:unknown):value is StoreScheduleClosureDates{
 if(!Array.isArray(value)||value.length>366)return false;
 const seen=new Set<string>();
 for(const date of value){
  if(typeof date!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(date)||Number(date.slice(0,4))<1||seen.has(date))return false;
  const parsed=new Date(`${date}T00:00:00Z`);
  if(Number.isNaN(parsed.getTime())||parsed.toISOString().slice(0,10)!==date)return false;
  seen.add(date);
 }
 return true;
}

export const MAX_STORE_SERVICE_AREAS=200;

export function isValidServiceAreaIds(value:unknown):value is number[]{
 if(!Array.isArray(value)||value.length>MAX_STORE_SERVICE_AREAS)return false;
 const seen=new Set<number>();
 for(const id of value){
  if(!storeId(id)||seen.has(id))return false;
  seen.add(id);
 }
 return true;
}

export function parseActiveServiceArea(value:unknown):ActiveServiceArea{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==5||
  !storeId(value.cityId)||!storeId(value.serviceAreaId)||
  typeof value.countryCode!=='string'||!/^[A-Z]{2}$/.test(value.countryCode))throw new ServiceError(503);
 return {
  cityId:value.cityId,
  countryCode:value.countryCode,
  cityName:trimmedText(value.cityName,100,503),
  serviceAreaId:value.serviceAreaId,
  serviceAreaName:trimmedText(value.serviceAreaName,100,503),
 };
}

function parseActiveServiceAreas(value:unknown):ActiveServiceArea[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const areas=value.map(parseActiveServiceArea);
 if(new Set(areas.map(a=>a.serviceAreaId)).size!==areas.length)throw new ServiceError(503);
 return areas;
}

export function parsePublished(value:unknown):PublishedStore{
 if(!record(value)||Array.isArray(value))throw new ServiceError(503);
 const hasAreas=Object.hasOwn(value,'serviceAreas');
 const hasPickups=Object.hasOwn(value,'pickupLocations');
 const hasStoreDel=Object.hasOwn(value,'storeDeliveryEnabled');
 const hasPlatDel=Object.hasOwn(value,'platformDeliveryEnabled');
 const hasNextOpening=Object.hasOwn(value,'nextOpeningAt');
 const hasPublishedAt=Object.hasOwn(value,'publishedAt');
 const hasDiscoveryLocation=Object.hasOwn(value,'discoveryLocation');
 const hasIndexable=Object.hasOwn(value,'indexable');
 const hasSearchMetadata=Object.hasOwn(value,'searchMetadata');
 const hasRating=Object.hasOwn(value,'rating');
 if(hasStoreDel!==hasPlatDel||Object.keys(value).length!==14+Number(hasAreas)+Number(hasPickups)+Number(hasNextOpening)+Number(hasPublishedAt)+Number(hasDiscoveryLocation)+Number(hasIndexable)+Number(hasSearchMetadata)+Number(hasRating)+(hasStoreDel?2:0)||!storeId(value.id)||
  (value.categoryId!==null&&!storeId(value.categoryId))||(hasIndexable&&typeof value.indexable!=='boolean')||typeof value.acceptingOrders!=='boolean'||typeof value.pickupEnabled!=='boolean'||typeof value.deliveryEnabled!=='boolean'||
  (!value.pickupEnabled&&!value.deliveryEnabled)||typeof value.scheduleEnabled!=='boolean'||typeof value.openNow!=='boolean'||
  value.timeZone!=='Asia/Aden'||(!value.scheduleEnabled&&!value.openNow))throw new ServiceError(503);
 if(hasNextOpening&&(!value.acceptingOrders||!value.scheduleEnabled||value.openNow||
  typeof value.nextOpeningAt!=='string'||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/.test(value.nextOpeningAt)||
  !Number.isFinite(Date.parse(value.nextOpeningAt))||
  new Date(value.nextOpeningAt).toISOString()!==value.nextOpeningAt.replace('Z','.000Z')))throw new ServiceError(503);
 if(hasDiscoveryLocation&&!isStoreDiscoveryPoint(value.discoveryLocation))throw new ServiceError(503);
 if(hasPublishedAt){
  const instant=value.publishedAt;
  if(typeof instant!=='string'||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,9})?Z$/.test(instant)||
   !Number.isFinite(Date.parse(instant.slice(0,19)+'Z'))||
   new Date(instant.slice(0,19)+'Z').toISOString().slice(0,19)!==instant.slice(0,19))throw new ServiceError(503);
 }
 if(hasStoreDel&&(typeof value.storeDeliveryEnabled!=='boolean'||typeof value.platformDeliveryEnabled!=='boolean'||
  (value.deliveryEnabled&&!value.storeDeliveryEnabled&&!value.platformDeliveryEnabled)))throw new ServiceError(503);
 let searchMetadata:PublishedStore['searchMetadata'];
 if(hasSearchMetadata){
  const seo=value.searchMetadata;
  if(!record(seo)||Object.keys(seo).length!==5||seo.path!==`/store/${value.id}`||
   (seo.robots!=='index,follow'&&seo.robots!=='noindex,follow')||
   (hasIndexable&&value.indexable!==(seo.robots==='index,follow')))throw new ServiceError(503);
  searchMetadata={path:seo.path,title:trimmedText(seo.title,120,503),
   description:trimmedText(seo.description,160,503),robots:seo.robots,siteName:trimmedText(seo.siteName,40,503)};
 }
 const pauseReason=optionalTrimmedText(value.pauseReason,200,false,503);
 if(value.acceptingOrders&&pauseReason!=='')throw new ServiceError(503);
 const weeklyHours=parseWeeklyHours(value.weeklyHours);
 if(value.scheduleEnabled&&value.openNow&&weeklyHours.every(day=>day.length===0))throw new ServiceError(503);
 if(hasNextOpening&&weeklyHours.every(day=>day.length===0))throw new ServiceError(503);
 let rating:PublishedStore['rating'];
 if(hasRating){
  const raw=value.rating;
  if(!record(raw)||Object.keys(raw).length!==2||
   typeof raw.count!=='number'||!Number.isSafeInteger(raw.count)||raw.count<0||
   typeof raw.total!=='number'||!Number.isSafeInteger(raw.total)||raw.total<0||raw.total>raw.count*5)
   throw new ServiceError(503);
  rating={count:raw.count,total:raw.total};
 }
 const serviceAreas=hasAreas?parseActiveServiceAreas(value.serviceAreas):[];
 return {id:value.id,categoryId:value.categoryId as number|null,name:trimmedText(value.name,100,503),address:trimmedText(value.address,240,503),
  activity:optionalTrimmedText(value.activity,80,false,503),city:trimmedText(value.city,80,503),
  acceptingOrders:value.acceptingOrders,pauseReason,
  pickupEnabled:value.pickupEnabled,deliveryEnabled:value.deliveryEnabled,
  storeDeliveryEnabled:hasStoreDel?value.storeDeliveryEnabled as boolean:true,
  platformDeliveryEnabled:hasStoreDel?value.platformDeliveryEnabled as boolean:true,
  scheduleEnabled:value.scheduleEnabled,openNow:value.openNow,timeZone:'Asia/Aden',weeklyHours,serviceAreas,
  ...(hasIndexable?{indexable:value.indexable as boolean}:{}),
  ...(searchMetadata?{searchMetadata}:{}),
  ...(rating?{rating}:{}),
  ...(hasNextOpening?{nextOpeningAt:value.nextOpeningAt as string}:{}),
  ...(hasPublishedAt?{publishedAt:value.publishedAt as string}:{}),
  ...(hasDiscoveryLocation?{discoveryLocation:value.discoveryLocation as NonNullable<PublishedStore['discoveryLocation']>}:{}),
  ...(hasPickups?{pickupLocations:parsePickupLocations(value.pickupLocations)}:{})};
}
export function matchesStoreAvailabilityInput(input:SetStoreAvailabilityInput,current:StoreAvailability){
 const same=(a:unknown,b:unknown)=>JSON.stringify(a)===JSON.stringify(b);
 const sorted=(ids:readonly number[])=>[...ids].sort((a,b)=>a-b);
 const hours=(week:StoreAvailability['weeklyHours'])=>week.map(day=>day.map(period=>[period.opensAt,period.closesAt]));
 return input.acceptingOrders===current.acceptingOrders&&input.pauseReason===current.pauseReason&&
  input.pickupEnabled===current.pickupEnabled&&input.deliveryEnabled===current.deliveryEnabled&&
  (input.storeDeliveryEnabled===undefined||input.storeDeliveryEnabled===current.storeDeliveryEnabled)&&
  (input.platformDeliveryEnabled===undefined||input.platformDeliveryEnabled===current.platformDeliveryEnabled)&&
  (input.platformCityId===undefined||input.platformCityId===current.platformCityId)&&
  (input.outsidePlatformHoursPolicy===undefined||input.outsidePlatformHoursPolicy===current.outsidePlatformHoursPolicy)&&
  (input.scheduleEnabled===undefined||input.scheduleEnabled===current.scheduleEnabled)&&
  (input.weeklyHours===undefined||same(hours(input.weeklyHours),hours(current.weeklyHours)))&&
  (input.closedDates===undefined||same([...input.closedDates].sort(),[...current.closedDates].sort()))&&
  (input.serviceAreaIds===undefined||same(sorted(input.serviceAreaIds),sorted(current.serviceAreas.map(a=>a.serviceAreaId))));
}

export function validStoreAvailabilityInput(value:unknown):value is SetStoreAvailabilityInput{
 if(!record(value)||Array.isArray(value))return false;
 const allowed=new Set(['acceptingOrders','pauseReason','pickupEnabled','deliveryEnabled','revision',
  'scheduleEnabled','weeklyHours','closedDates','serviceAreaIds','storeDeliveryEnabled','platformDeliveryEnabled','platformCityId','outsidePlatformHoursPolicy']);
 if(Object.keys(value).some(key=>!allowed.has(key))||typeof value.acceptingOrders!=='boolean'||
  typeof value.pickupEnabled!=='boolean'||typeof value.deliveryEnabled!=='boolean'||(!value.pickupEnabled&&!value.deliveryEnabled)||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision)||
  (value.storeDeliveryEnabled!==undefined&&typeof value.storeDeliveryEnabled!=='boolean')||
  (value.platformDeliveryEnabled!==undefined&&typeof value.platformDeliveryEnabled!=='boolean')||
  (value.platformCityId!==undefined&&(!Number.isSafeInteger(value.platformCityId)||Number(value.platformCityId)<1))||
  (value.outsidePlatformHoursPolicy!==undefined&&value.outsidePlatformHoursPolicy!=='delivery_only'&&value.outsidePlatformHoursPolicy!=='all_orders')||
  (value.deliveryEnabled&&value.storeDeliveryEnabled===false&&value.platformDeliveryEnabled===false)||
  ((value.scheduleEnabled!==undefined||value.weeklyHours!==undefined)&&
   (typeof value.scheduleEnabled!=='boolean'||!isValidWeeklyHours(value.weeklyHours)))||
  (value.closedDates!==undefined&&!isValidScheduleClosureDates(value.closedDates))||
  (value.serviceAreaIds!==undefined&&!isValidServiceAreaIds(value.serviceAreaIds)))return false;
 try{
  const reason=optionalTrimmedText(value.pauseReason,200,false,400);
  return !value.acceptingOrders||reason==='';
 }catch{return false}
}

export function parseStoreAvailability(value:unknown):StoreAvailability{
 if(!record(value)||Array.isArray(value))throw new ServiceError(503);
 const hasAreas=Object.hasOwn(value,'serviceAreas');
 const hasStoreDel=Object.hasOwn(value,'storeDeliveryEnabled');
 const hasPlatDel=Object.hasOwn(value,'platformDeliveryEnabled');
 const hasCity=Object.hasOwn(value,'platformCityId');
 if((hasCity&&(!Number.isSafeInteger(value.platformCityId)||Number(value.platformCityId)<1))||
  (value.outsidePlatformHoursPolicy!=='delivery_only'&&value.outsidePlatformHoursPolicy!=='all_orders')||
  hasStoreDel!==hasPlatDel||Object.keys(value).length!==11+Number(hasCity)+Number(hasAreas)+(hasStoreDel?2:0)||typeof value.acceptingOrders!=='boolean'||
  typeof value.pickupEnabled!=='boolean'||typeof value.deliveryEnabled!=='boolean'||
  (!value.pickupEnabled&&!value.deliveryEnabled)||
  typeof value.scheduleEnabled!=='boolean'||typeof value.openNow!=='boolean'||value.timeZone!=='Asia/Aden'||
  (!value.scheduleEnabled&&!value.openNow)||
  typeof value.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(value.revision))throw new ServiceError(503);
 if(hasStoreDel&&(typeof value.storeDeliveryEnabled!=='boolean'||typeof value.platformDeliveryEnabled!=='boolean'||
  (value.deliveryEnabled&&!value.storeDeliveryEnabled&&!value.platformDeliveryEnabled)))throw new ServiceError(503);
 const pauseReason=optionalTrimmedText(value.pauseReason,200,false,503);
 if(value.acceptingOrders&&pauseReason!=='')throw new ServiceError(503);
 const weeklyHours=parseWeeklyHours(value.weeklyHours);
 if(!isValidScheduleClosureDates(value.closedDates))throw new ServiceError(503);
 if(value.scheduleEnabled&&value.openNow&&weeklyHours.every(day=>day.length===0))throw new ServiceError(503);
 const serviceAreas=hasAreas?parseActiveServiceAreas(value.serviceAreas):[];
 return {acceptingOrders:value.acceptingOrders,pauseReason,pickupEnabled:value.pickupEnabled,
  ...(hasCity?{platformCityId:value.platformCityId as number}:{}),outsidePlatformHoursPolicy:value.outsidePlatformHoursPolicy,
  deliveryEnabled:value.deliveryEnabled,
  storeDeliveryEnabled:hasStoreDel?value.storeDeliveryEnabled as boolean:true,
  platformDeliveryEnabled:hasStoreDel?value.platformDeliveryEnabled as boolean:true,
  scheduleEnabled:value.scheduleEnabled,openNow:value.openNow,
  timeZone:'Asia/Aden',weeklyHours,closedDates:value.closedDates,serviceAreas,revision:value.revision};
}


export function sameWeeklyHours(left:WeeklyHours,right:WeeklyHours):boolean{
 return left.length===right.length&&left.every((day,index)=>day.length===right[index]!.length&&day.every((period,periodIndex)=>
  period.opensAt===right[index]![periodIndex]!.opensAt&&period.closesAt===right[index]![periodIndex]!.closesAt));
}
