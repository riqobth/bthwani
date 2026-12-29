import {parseProductContent} from './product-content';
import {validPreparationIdentityVersion} from './offer-preparation-note';
import {isValidWeeklyHours} from '../merchants/stores-validation';
import {parsePickupBranches} from './pickup-branches';
import { measuredPriceMinor } from './measurement-price';
import type { components } from '../../generated/api.generated';
import { ServiceError } from '../../service-error';
import { isNonNilUuid, nonnegativeMinor, record, storeId, trimmedText, validCurrencyCode } from '../../validation/primitives';

type Schemas=components['schemas'];
export type MeasurementKind = Schemas['MeasurementKind'];
export type MeasuredBaseUnit = 'غ' | 'مل' | 'مم';
type MeasuredFields={baseUnit:MeasuredBaseUnit;basisBase:1000};
export type MeasuredQuantity = Omit<Schemas['MeasuredQuantity'],keyof MeasuredFields>&MeasuredFields;
export type VariableOffer = Omit<Schemas['VariableOffer'],keyof MeasuredFields>&MeasuredFields;
export type OwnerVariableOffer = Omit<Schemas['OwnerVariableOffer'],keyof MeasuredFields>&MeasuredFields;
export type CreateVariableOfferInput=Schemas['CreateVariableOfferInput'];
export type UpdateVariableOfferInput=Schemas['UpdateVariableOfferInput'];

export function measurementUnit(kind:MeasurementKind):MeasuredBaseUnit{
 return kind==='mass'?'غ':kind==='volume'?'مل':'مم';
}
export function validMeasurementKind(value:unknown):value is MeasurementKind{
 return value==='mass'||value==='volume'||value==='length';
}
export function validOfferRevision(value:unknown):value is string{
 return typeof value==='string'&&/^[1-9][0-9]{0,18}$/.test(value)&&
  (value.length<19||value<='9223372036854775807');
}
export function validBaseAmount(value:unknown,zero=false):value is number{
 return typeof value==='number'&&Number.isInteger(value)&&value>=(zero?0:1)&&value<=2147483647;
}
export function parseMeasuredQuantity(value:unknown,status=503):MeasuredQuantity{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==8||
  !validMeasurementKind(value.kind)||value.baseUnit!==measurementUnit(value.kind)||value.basisBase!==1000||
  !validBaseAmount(value.requestedBase)||!nonnegativeMinor(value.rateMinor)||!validCurrencyCode(value.currency)||
  !validOfferRevision(value.offerRevision)||!nonnegativeMinor(value.amountMinor)||
  measuredPriceMinor(value.rateMinor,value.requestedBase)!==value.amountMinor)throw new ServiceError(status);
 // Use one field order for reviewed requests and server readback. JSON object
 // order differs between Go and the client, while checkout compares snapshots.
 return {kind:value.kind,baseUnit:measurementUnit(value.kind),requestedBase:value.requestedBase,basisBase:1000,
  rateMinor:value.rateMinor,currency:value.currency,offerRevision:value.offerRevision,amountMinor:value.amountMinor};
}
export function sameMeasuredQuantity(a:MeasuredQuantity|undefined,b:MeasuredQuantity|undefined):boolean{
 if(!a||!b)return a===b;
 return a.kind===b.kind&&a.baseUnit===b.baseUnit&&a.requestedBase===b.requestedBase&&a.basisBase===b.basisBase&&
  a.rateMinor===b.rateMinor&&a.currency===b.currency&&a.offerRevision===b.offerRevision&&a.amountMinor===b.amountMinor;
}
export function reviewedMeasurement(offer:VariableOffer,requestedBase:number,branchId?:string):MeasuredQuantity|null{
 const selectable=branchId===undefined?offer.centralPickup:offer.pickupBranchIds.includes(branchId);
 if(!validBaseAmount(requestedBase)||!selectable||(offer.purchaseLimit!==undefined&&requestedBase>offer.purchaseLimit))return null;
 const amountMinor=measuredPriceMinor(offer.rateMinor,requestedBase);
 return amountMinor===null?null:{kind:offer.kind,baseUnit:offer.baseUnit,requestedBase,basisBase:1000,
  rateMinor:offer.rateMinor,currency:offer.currency,offerRevision:offer.revision,amountMinor};
}
export function parseVariableOffer(value:unknown,store:number,owner:true):OwnerVariableOffer;
export function parseVariableOffer(value:unknown,store:number,owner?:false):VariableOffer;
export function parseVariableOffer(value:unknown,store:number,owner=false):VariableOffer|OwnerVariableOffer{
 if(!record(value)||Array.isArray(value)||value.storeId!==store||!storeId(value.itemId)||
  typeof value.title!=='string'||!value.title.trim()||Array.from(value.title).length>120||
  !validMeasurementKind(value.kind)||value.baseUnit!==measurementUnit(value.kind)||value.basisBase!==1000||
  !nonnegativeMinor(value.rateMinor)||!validCurrencyCode(value.currency)||!validOfferRevision(value.revision))
  throw new ServiceError(503);
 if(owner){
  if(Object.keys(value).length!==14||!validBaseAmount(value.availableBase,true)||
   !validBaseAmount(value.centralAvailableBase,true)||!Array.isArray(value.pickupStock)||value.pickupStock.length>30||
   !isNonNilUuid(value.stockId)||typeof value.available!=='boolean')throw new ServiceError(503);
  let previous='',maximum=value.centralAvailableBase;
  for(const branch of value.pickupStock){
   if(!record(branch)||Object.keys(branch).length!==2||!isNonNilUuid(branch.branchId)||
    !validBaseAmount(branch.availableBase)||branch.branchId!==branch.branchId.toLowerCase()||branch.branchId<=previous)
    throw new ServiceError(503);
   previous=branch.branchId;maximum=Math.max(maximum,branch.availableBase);
  }
  if(value.availableBase!==maximum)throw new ServiceError(503);
 }else{
  const hasPreparation=Object.hasOwn(value,'preparationNoteAllowed');
  if(hasPreparation!==Object.hasOwn(value,'preparationNoteIdentityVersion')||(hasPreparation&&(value.preparationNoteAllowed!==true||!validPreparationIdentityVersion(value.preparationNoteIdentityVersion))))throw new ServiceError(503);
  const hasLimit=Object.hasOwn(value,'purchaseLimit');
  const hasHours=Object.hasOwn(value,'orderingHours');
  const content=parseProductContent(value.content);
  if(Object.keys(value).length!==11+Number(content!==undefined)+2*Number(hasPreparation)+Number(hasLimit)+2*Number(hasHours)||(hasHours!==Object.hasOwn(value,'orderingHoursOpen'))||(hasHours&&typeof value.orderingHoursOpen!=='boolean')||(hasHours&&!isValidWeeklyHours(value.orderingHours))||(hasLimit&&!validBaseAmount(value.purchaseLimit)))throw new ServiceError(503);
  parsePickupBranches(value.centralPickup,value.pickupBranchIds);
 }
 trimmedText(value.title,120,503);
 return value as VariableOffer|OwnerVariableOffer;
}
