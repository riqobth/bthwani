import type {PickupLocation,PublishedStore,VariableOffer} from '@bthwani/api-client';

export type MeasuredPickup=
 |{type:'central';name:string;city:string;address:string}
 |{type:'branch';location:PickupLocation};

export function centralMeasuredPickup(store:PublishedStore):MeasuredPickup{
 return {type:'central',name:store.name,city:store.city,address:store.address};
}
export function defaultMeasuredPickup(store:PublishedStore,offer:VariableOffer):MeasuredPickup|undefined{
 if(offer.centralAvailableBase>0)return centralMeasuredPickup(store);
 const branches=(store.pickupLocations??[]).filter(location=>offer.pickupStock.some(s=>s.branchId===location.branchId));
 const only=branches[0];
 return branches.length===1&&only?{type:'branch',location:only}:undefined;
}
export function currentMeasuredPickup(store:PublishedStore,pickup:MeasuredPickup|undefined):boolean{
 if(!pickup)return false;
 if(pickup.type==='central')return pickup.name===store.name&&pickup.city===store.city&&pickup.address===store.address;
 const selected=pickup.location;
 const current=store.pickupLocations?.find(location=>location.branchId===selected.branchId);
 return !!current&&current.revision===selected.revision&&current.name===selected.name&&current.address===selected.address&&
  current.cityName===selected.cityName&&current.serviceAreaName===selected.serviceAreaName;
}
export function measuredPickupSelection(pickup:MeasuredPickup|undefined){
 return pickup?.type==='branch'?{branchId:pickup.location.branchId,revision:pickup.location.revision}:undefined;
}
