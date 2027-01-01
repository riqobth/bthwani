import {isStoreDiscoveryPoint,type StoreDiscoveryPoint,type CustomerAddress} from '@bthwani/api-client';

export type NearbyOrigin={
 scope:string|undefined;label:string;point:StoreDiscoveryPoint;
 address?:{id:number;revision:string;serviceAreaId:number};
};

export function straightLineKm(a:StoreDiscoveryPoint,b:StoreDiscoveryPoint):number{
 if(!isStoreDiscoveryPoint(a)||!isStoreDiscoveryPoint(b))return Number.NaN;
 const rad=Math.PI/180;
 const dLat=(b.latitude-a.latitude)*rad,dLon=(b.longitude-a.longitude)*rad;
 const h=Math.sin(dLat/2)**2+Math.cos(a.latitude*rad)*Math.cos(b.latitude*rad)*Math.sin(dLon/2)**2;
 return 6371.0088*2*Math.asin(Math.sqrt(Math.min(1,Math.max(0,h))));
}
export function addressOrigin(address:CustomerAddress,scope:string):NearbyOrigin|null{
 const point={latitude:address.latitude,longitude:address.longitude};
 if(!address.serviceAreaActive||!isStoreDiscoveryPoint(point))return null;
 return {scope,label:address.label,point,address:{id:address.id,revision:address.revision,serviceAreaId:address.serviceAreaId}};
}
export function stillAuthorizedOrigin(origin:NearbyOrigin,addresses:CustomerAddress[],scope:string){
 if(origin.scope!==scope)return false;
 if(!origin.address)return true;
 const current=addresses.find(a=>a.id===origin.address?.id&&a.revision===origin.address.revision);
 const resolved=current&&addressOrigin(current,scope);
 return !!resolved&&resolved.address?.serviceAreaId===origin.address.serviceAreaId&&resolved.point.latitude===origin.point.latitude&&resolved.point.longitude===origin.point.longitude;
}
const number=new Intl.NumberFormat('ar',{maximumFractionDigits:1});
export function distanceLabel(km:number){
 if(!Number.isFinite(km)||km<0)return 'المسافة غير متاحة';
 if(km<0.1)return 'أقل من ١٠٠ م';
 if(km<1)return `نحو ${number.format(Math.round(km*1000/10)*10)} م`;
 return `نحو ${number.format(km)} كم`;
}
export function compactDistanceLabel(km:number){
 if(!Number.isFinite(km)||km<0)return undefined;
 return `${km.toFixed(2)} كيلو`;
}
