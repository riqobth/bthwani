export type DestinationPoint = {latitude:number;longitude:number};
export type DeviceLocationResult =
 | {status:'located';point:DestinationPoint;accuracy:number|null}
 | {status:'denied'|'unavailable'};

// Local UX assumption for an optional check, not a delivery or pricing rule.
export const destinationDistanceWarningMeters=1000;

export function destinationDistanceMeters(a:DestinationPoint,b:DestinationPoint):number|null {
 const valid=({latitude,longitude}:DestinationPoint)=>Number.isFinite(latitude)&&Number.isFinite(longitude)&&
  Math.abs(latitude)<=90&&Math.abs(longitude)<=180;
 if(!valid(a)||!valid(b))return null;
 const radians=(degrees:number)=>degrees*Math.PI/180;
 const lat=radians(b.latitude-a.latitude),lon=radians(b.longitude-a.longitude);
 const h=Math.sin(lat/2)**2+Math.cos(radians(a.latitude))*Math.cos(radians(b.latitude))*Math.sin(lon/2)**2;
 return 6371000*2*Math.asin(Math.sqrt(Math.max(0,Math.min(1,h))));
}

export type DestinationAssessment =
 | {kind:'near'|'far';meters:number}
 | {kind:'denied'|'unavailable'};

export function assessDestinationLocation(result:DeviceLocationResult,point:DestinationPoint):DestinationAssessment{
 if(result.status!=='located')return {kind:result.status};
 const meters=destinationDistanceMeters(result.point,point);
 // Avoid a warning when the device fix is too imprecise to support it.
 if(meters===null||result.accuracy===null||!Number.isFinite(result.accuracy)||
    result.accuracy<0||result.accuracy>destinationDistanceWarningMeters/2)return {kind:'unavailable'};
 return {kind:meters>destinationDistanceWarningMeters+result.accuracy?'far':'near',meters};
}

export function destinationReviewBlocks(review:{key:string;confirmed:boolean}|null,key:string|null):boolean {
 return !!key&&review?.key===key&&!review.confirmed;
}
