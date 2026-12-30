import {record,storeId,nonnegativeMinor} from '../../validation/primitives';

export function validQuantityOffer(value:unknown):boolean{
 if(!record(value)||!storeId(value.buyQuantity)||value.buyQuantity>100||!storeId(value.rewardQuantity)||value.rewardQuantity>100)return false;
 return [value.qualifyingItemIds,value.rewardItemIds].every(ids=>Array.isArray(ids)&&ids.length>0&&ids.length<=50&&
  ids.every(storeId)&&new Set(ids).size===ids.length);
}

export function validQuantityAllocations(value:unknown,bps?:number):value is {
 itemId:number;quantity:number;unitPriceMinor:number;identityVersion:string;qualifyingQuantity:number;
 rewardQuantity:number;unitDiscountMinor:number;discountMinor:number;
}[]{
 if(!Array.isArray(value)||value.length<1||value.length>50)return false;
 let previous=0;
 for(const a of value){
  if(!record(a)||!storeId(a.itemId)||a.itemId<=previous||!storeId(a.quantity)||a.quantity>10000||
   !nonnegativeMinor(a.unitPriceMinor)||!nonnegativeMinor(a.qualifyingQuantity)||!nonnegativeMinor(a.rewardQuantity)||
   a.qualifyingQuantity+a.rewardQuantity>a.quantity||typeof a.identityVersion!=='string'||!/^[a-f0-9]{64}$/.test(a.identityVersion)||
   !nonnegativeMinor(a.unitDiscountMinor)||!nonnegativeMinor(a.discountMinor)||
   BigInt(a.unitDiscountMinor)*BigInt(a.rewardQuantity)!==BigInt(a.discountMinor)||
   (bps!==undefined&&BigInt(a.unitDiscountMinor)!==BigInt(a.unitPriceMinor)*BigInt(bps)/10000n))return false;
  previous=a.itemId;
 }
 return true;
}
