import type {StoreDiscoveryLocation,StoreDiscoveryLocationInput,StoreDiscoveryPoint} from './contracts';
import {ServiceError} from '../../service-error';
import {record,trimmedText,validDraftText} from '../../validation/primitives';

export function validLocationReviewReason(value:unknown):value is string{
 return typeof value==='string'&&value.length>0&&value===value.trim()&&Array.from(value).length<=500&&validDraftText(value);
}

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
 const hasReviews=keys.includes('reviews');
 const expectedLen=(hasPending?8:6)+(hasReviews?1:0);
 if(!record(value)||Array.isArray(value)||keys.length!==expectedLen||
  !revision(value.revision,true)||!revision(value.profileRevision,false)||!coordinates(value.latitude,value.longitude))
  throw new ServiceError(503);
 if(hasPending&&!coordinates(value.pendingLatitude??null,value.pendingLongitude??null))
  throw new ServiceError(503);
 const reviews=hasReviews?value.reviews:undefined;
 if(hasReviews&&(!Array.isArray(reviews)||reviews.length>100||reviews.some((r,i)=>
  !record(r)||Array.isArray(r)||Object.keys(r).length!==8||
  !Number.isSafeInteger(r.storeId)||Number(r.storeId)<1||!Number.isSafeInteger(r.actorId)||Number(r.actorId)<1||
  !revision(r.beforeRevision,false)||!revision(r.afterRevision,false)||!revision(r.profileRevision,false)||
  BigInt(r.afterRevision)!==BigInt(r.beforeRevision)+BigInt(1)||
  (i>0&&BigInt(reviews[i-1].beforeRevision)<=BigInt(r.beforeRevision))||
  (r.decision!=='approved'&&r.decision!=='rejected')||!validLocationReviewReason(r.reason)||
  typeof r.reviewedAt!=='string'||!Number.isFinite(Date.parse(r.reviewedAt)))))
  throw new ServiceError(503);
 return {city:trimmedText(value.city,80,503),address:trimmedText(value.address,240,503),
  profileRevision:value.profileRevision,revision:value.revision,
  latitude:value.latitude as number|null,longitude:value.longitude as number|null,
  ...(hasPending?{pendingLatitude:(value.pendingLatitude??null) as number|null,pendingLongitude:(value.pendingLongitude??null) as number|null}:{}),
  ...(hasReviews?{reviews:reviews as NonNullable<StoreDiscoveryLocation['reviews']>}:{})};
}
