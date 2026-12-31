import type {ActiveServiceArea,CreateCustomerAddressInput,CustomerAddress,UpdateCustomerAddressInput} from './contracts';
import { ServiceError } from '../../service-error';
import { record,storeId,trimmedText } from '../../validation/primitives';

const revPattern=/^[1-9][0-9]{0,18}$/;
function addressPin(lat:unknown,lon:unknown,status:number){
 if(lat==null&&lon==null)return {latitude:null,longitude:null};
 if(typeof lat!=='number'||typeof lon!=='number'||!Number.isFinite(lat)||!Number.isFinite(lon)||
  lat < -90||lat > 90||lon < -180||lon > 180)throw new ServiceError(status);
 return {latitude:lat,longitude:lon};
}

export function parseCustomerAddress(value:unknown):CustomerAddress{
 if(!record(value)||Array.isArray(value)||![12,14].includes(Object.keys(value).length)||
  !storeId(value.id)||!storeId(value.serviceAreaId)||!storeId(value.cityId)||
  typeof value.countryCode!=='string'||!/^[A-Z]{2}$/.test(value.countryCode)||
  typeof value.serviceAreaActive!=='boolean'||typeof value.isDefault!=='boolean'||
  typeof value.revision!=='string'||!revPattern.test(value.revision))throw new ServiceError(503);
 return {
  id:value.id,
  label:trimmedText(value.label,60,503),
  serviceAreaId:value.serviceAreaId,
  cityId:value.cityId,
  countryCode:value.countryCode,
  cityName:trimmedText(value.cityName,100,503),
  serviceAreaName:trimmedText(value.serviceAreaName,100,503),
  serviceAreaActive:value.serviceAreaActive,
  address:trimmedText(value.address,240,503),
  recipientName:trimmedText(value.recipientName,100,503),
  isDefault:value.isDefault,
  revision:value.revision,
  ...(Object.hasOwn(value,'latitude')||Object.hasOwn(value,'longitude')
   ?addressPin(value.latitude,value.longitude,503):{}),
 };
}

export function parseCustomerAddresses(value:unknown):CustomerAddress[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseCustomerAddress);
 if(new Set(rows.map(r=>r.id)).size!==rows.length)throw new ServiceError(503);
 if(rows.filter(r=>r.isDefault).length>1)throw new ServiceError(503);
 return rows;
}

export function validateCreateAddressInput(body:CreateCustomerAddressInput):CreateCustomerAddressInput{
 if(!record(body)||!storeId(body.serviceAreaId)||typeof body.isDefault!=='boolean')throw new ServiceError(400);
 return {
  label:trimmedText(body.label,60,400),
  serviceAreaId:body.serviceAreaId,
  address:trimmedText(body.address,240,400),
  recipientName:trimmedText(body.recipientName,100,400),
  isDefault:body.isDefault,
  ...(Object.hasOwn(body,'latitude')||Object.hasOwn(body,'longitude')
   ?addressPin(body.latitude,body.longitude,400):{}),
 };
}

export function validateUpdateAddressInput(body:UpdateCustomerAddressInput):UpdateCustomerAddressInput{
 if(!record(body)||typeof body.revision!=='string'||!revPattern.test(body.revision))throw new ServiceError(400);
 const base=validateCreateAddressInput(body);
 return {...base,revision:body.revision};
}

import type {City,OperatorServiceArea,PublicCity} from './contracts';
import { validDraftText } from '../../validation/primitives';

export function exactRecord(value:unknown,keys:string[]):value is Record<string,unknown>{
 return record(value)&&Object.keys(value).length===keys.length&&keys.every(key=>Object.hasOwn(value,key));
}

export function boundedText(value:unknown,max:number):value is string{
 return typeof value==='string'&&value.length>0&&Array.from(value).length<=max&&
  !/^\p{White_Space}|\p{White_Space}$/u.test(value)&&validDraftText(value);
}

export const revisionPattern=/^[1-9][0-9]{0,18}$/;

export function parseCity(value:unknown,id?:number):City{
 if(!exactRecord(value,['id','countryCode','name','active','revision'])||!Number.isSafeInteger(value.id)||Number(value.id)<1||
  (id!==undefined&&value.id!==id)||typeof value.countryCode!=='string'||!/^[A-Z]{2}$/.test(value.countryCode)||
  !boundedText(value.name,100)||typeof value.active!=='boolean'||typeof value.revision!=='string'||!revisionPattern.test(value.revision))throw new ServiceError(503);
 return value as unknown as City;
}

export function parsePublicCity(value:unknown):PublicCity{
 if(!exactRecord(value,['id','countryCode','name'])||!Number.isSafeInteger(value.id)||Number(value.id)<1||
  typeof value.countryCode!=='string'||!/^[A-Z]{2}$/.test(value.countryCode)||!boundedText(value.name,100))throw new ServiceError(503);
 return value as unknown as PublicCity;
}

export function parsePublicCities(value:unknown):PublicCity[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const cities=value.map(parsePublicCity);
 if(new Set(cities.map(city=>city.id)).size!==cities.length)throw new ServiceError(503);
 return cities;
}

export function parseOperatorArea(value:unknown):OperatorServiceArea{
 if(!exactRecord(value,['cityId','countryCode','cityName','cityActive','cityRevision','serviceAreaId','serviceAreaName','serviceAreaActive','serviceAreaRevision'])||
  !Number.isSafeInteger(value.cityId)||Number(value.cityId)<1||typeof value.countryCode!=='string'||!/^[A-Z]{2}$/.test(value.countryCode)||
  !boundedText(value.cityName,100)||typeof value.cityActive!=='boolean'||typeof value.cityRevision!=='string'||!revisionPattern.test(value.cityRevision)||
  (value.serviceAreaId!==null&&(!Number.isSafeInteger(value.serviceAreaId)||Number(value.serviceAreaId)<1))||
  (value.serviceAreaName!==null&&!boundedText(value.serviceAreaName,100))||
  (value.serviceAreaActive!==null&&typeof value.serviceAreaActive!=='boolean')||
  (value.serviceAreaRevision!==null&&(typeof value.serviceAreaRevision!=='string'||!revisionPattern.test(value.serviceAreaRevision))))throw new ServiceError(503);
 return value as unknown as OperatorServiceArea;
}

function parseActiveServiceArea(value:unknown):ActiveServiceArea{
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

export function parseActiveServiceAreas(value:unknown):ActiveServiceArea[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const areas=value.map(parseActiveServiceArea);
 if(new Set(areas.map(a=>a.serviceAreaId)).size!==areas.length)throw new ServiceError(503);
 return areas;
}
