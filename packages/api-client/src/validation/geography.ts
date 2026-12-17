import type { CustomerAddress,CreateCustomerAddressInput,UpdateCustomerAddressInput } from '../contracts';
import { ServiceError } from '../service-error';
import { record,storeId,trimmedText } from './primitives';

const revPattern=/^[1-9][0-9]{0,18}$/;

export function parseCustomerAddress(value:unknown):CustomerAddress{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==12||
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
 };
}

export function validateUpdateAddressInput(body:UpdateCustomerAddressInput):UpdateCustomerAddressInput{
 if(!record(body)||typeof body.revision!=='string'||!revPattern.test(body.revision))throw new ServiceError(400);
 const base=validateCreateAddressInput(body);
 return {...base,revision:body.revision};
}
