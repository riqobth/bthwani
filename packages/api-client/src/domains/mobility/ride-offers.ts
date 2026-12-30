import type {components} from '../../generated/api.generated';
import {ServiceError} from '../../service-error';
import {isTimestamp,record,storeId,validCurrencyCode} from '../../validation/primitives';
import type {ClientContext} from '../../client-context';
import type {Session} from '../identity/contracts';
import type {Ride} from './contracts';
import {parseRideFareEstimate} from './fare-estimate';

export type RideFareOffer=components['schemas']['RideFareOffer'];
export type RideFareOffers=components['schemas']['RideFareOffers'];
export type CustomerRideOffersWithBasis=components['schemas']['CustomerRideOffersWithBasis'];
const invalid=():never=>{throw new ServiceError(503)};
export function parseRideFareOffer(v:unknown,rideId:number):RideFareOffer{
 if(!record(v)||Array.isArray(v)||Object.keys(v).length!==8||!storeId(v.id)||v.rideId!==rideId||
  !storeId(v.captainId)||!storeId(v.amountMinor)||!storeId(v.ceilingMinor)||v.amountMinor>v.ceilingMinor||
  !validCurrencyCode(v.currency)||!isTimestamp(v.expiresAt)||typeof v.selected!=='boolean')return invalid();
 return v as RideFareOffer;
}
function parseOffers(v:unknown,id:number):RideFareOffers{
 if(!record(v)||Array.isArray(v)||Object.keys(v).length!==3||!storeId(v.revision)||
  (v.autoCeilingMinor!==null&&!storeId(v.autoCeilingMinor))||!Array.isArray(v.offers)||v.offers.length>5)return invalid();
 const offers=v.offers.map(o=>parseRideFareOffer(o,id));
 if(new Set(offers.map(o=>o.id)).size!==offers.length||new Set(offers.map(o=>o.captainId)).size!==offers.length)return invalid();
 return {...v,offers} as RideFareOffers;
}
function parseOffersWithBasis(v:unknown,id:number):CustomerRideOffersWithBasis{
 if(!record(v)||Array.isArray(v)||Object.keys(v).length!==3||!Array.isArray(v.offers))return invalid();
 const entries=v.offers.map(entry=>{
  if(!record(entry)||Array.isArray(entry)||Object.keys(entry).some(k=>!['offer','estimate','minimumFareMinor'].includes(k))||
   (entry.estimate!==undefined&&entry.minimumFareMinor!==undefined))return invalid();
  const offer=parseRideFareOffer(entry.offer,id);
  const estimate=entry.estimate===undefined?undefined:parseRideFareEstimate(entry.estimate);
  const minimum=entry.minimumFareMinor;
  if(offer.ceilingMinor%2!==0||(estimate&&(estimate.currency!==offer.currency||estimate.estimatedTotalMinor!==offer.ceilingMinor/2))||
   (minimum!==undefined&&(!storeId(minimum)||minimum!==offer.ceilingMinor/2)))return invalid();
  return {offer,...(estimate?{estimate}:{}),...(minimum!==undefined?{minimumFareMinor:minimum as number}:{})};
 });
 parseOffers({...v,offers:entries.map(e=>e.offer)},id);
 return {...v,offers:entries} as CustomerRideOffersWithBasis;
}
export function rideOfferOperations({api,headers,writeHeaders,bounded}:ClientContext,parseRide:(v:unknown)=>Ride){
 return {
  customerRideOffersWithBasis:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/mobility/ride-offers/{id}/basis',{signal,cache:'no-store',headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseOffersWithBasis(r.data,id);
  }),
  customerRideOffers:(s:Session,id:number)=>bounded(async signal=>{
   if(!storeId(id))throw new ServiceError(400);
   const r=await api.GET('/mobility/ride-offers/{id}',{signal,headers:headers(s),params:{path:{id}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parseOffers(r.data,id);
  }),
  setRideAutoFare:(s:Session,id:number,revision:number,ceilingMinor:number|null)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(revision)||(ceilingMinor!==null&&!storeId(ceilingMinor)))throw new ServiceError(400);
   const r=await api.POST('/mobility/ride-offers/{id}/auto',{signal,headers:writeHeaders(s),params:{path:{id}},body:{revision,ceilingMinor}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=parseOffers(r.data,id);
   if(result.autoCeilingMinor!==ceilingMinor) return invalid();
   return result;
  }),
  selectRideOffer:(s:Session,id:number,revision:number,offerId:number)=>bounded(async signal=>{
   if(!storeId(id)||!storeId(revision)||!storeId(offerId))throw new ServiceError(400);
   const r=await api.POST('/mobility/ride-offers/{id}/select',{signal,headers:writeHeaders(s),params:{path:{id}},body:{revision,offerId}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const ride=parseRide(r.data);
   if(ride.id!==id||ride.status==='requested'||!ride.fareApproved)return invalid();
   return ride;
  }),
  submitCaptainRideOffer:(s:Session,id:number,revision:number,amountMinor:number,binding?:{
   vehicleId:number;selectionRevision:number;identityRevision:number;
  })=>bounded(async signal=>{
   if(!storeId(id)||!storeId(revision)||!storeId(amountMinor)||
    (binding&&(!storeId(binding.vehicleId)||!storeId(binding.selectionRevision)||!storeId(binding.identityRevision))))throw new ServiceError(400);
   const r=await api.POST('/captain/rides/{id}/offers',{signal,headers:writeHeaders(s),params:{path:{id}},body:{revision,amountMinor,...binding}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const result=parseRideFareOffer(r.data,id);
   if(result.amountMinor!==amountMinor)return invalid();
   return result;
  }),
 };
}
