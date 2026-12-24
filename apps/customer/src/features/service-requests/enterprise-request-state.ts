import {parseCoordinatePairInput,validDraftText,type ServiceRequest} from '@bthwani/api-client';

export const serviceRequestStatusText:Record<ServiceRequest['status'],string>={
 requested:'بانتظار عرض السعر',quoted:'عرض السعر جاهز',accepted:'تم قبول العرض',cancelled:'ملغي',
 in_progress:'قيد التنفيذ',completed:'اكتمل التنفيذ',
};

export function validServiceText(value:string,limit:number):boolean {
 return value.length>0&&value===value.trim()&&Array.from(value).length<=limit&&validDraftText(value);
}

export function serviceLocations(
 required:boolean,pickupAddress:string,pickupLat:string,pickupLng:string,
 dropoffAddress:string,dropoffLat:string,dropoffLng:string,
) {
 const values=[pickupAddress,pickupLat,pickupLng,dropoffAddress,dropoffLat,dropoffLng].map(v=>v.trim());
 if(values.every(v=>!v))return required?null:{};
 const [pickup,pLat,pLng,dropoff,dLat,dLng]=values;
 const p=parseCoordinatePairInput(pLat??'',pLng??''),d=parseCoordinatePairInput(dLat??'',dLng??'');
 if(!validServiceText(pickup??'',240)||!validServiceText(dropoff??'',240)||
  p==='invalid'||d==='invalid'||p.lat===null||p.lng===null||d.lat===null||d.lng===null)return null;
 return {pickupAddress:pickup??'',pickupLatitude:p.lat,pickupLongitude:p.lng,
  dropoffAddress:dropoff??'',dropoffLatitude:d.lat,dropoffLongitude:d.lng};
}

export function serviceQuoteExpired(expiresAt:string,now=Date.now()):boolean {
 const expires=Date.parse(expiresAt);
 return !Number.isFinite(expires)||expires<=now;
}

export function serviceQuoteAccepted(
 row:Pick<ServiceRequest,'status'|'acceptedQuoteRevision'>,revision:number,
):boolean {
 return (row.status==='accepted'||row.status==='in_progress'||row.status==='completed')&&
  row.acceptedQuoteRevision===revision;
}
