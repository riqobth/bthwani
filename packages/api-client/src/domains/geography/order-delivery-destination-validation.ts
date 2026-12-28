import type {DeliveryDestinationInput,OrderDeliveryDestination} from '../commerce/contracts';
import {ServiceError} from '../../service-error';
import {record,storeId,trimmedText} from '../../validation/primitives';

function deliveryPin(value:Record<string,unknown>,base:number,status:number):{latitude?:number;longitude?:number}{
 const hasLat=Object.hasOwn(value,'latitude'),hasLon=Object.hasOwn(value,'longitude');
 if(!hasLat&&!hasLon&&Object.keys(value).length===base)return {};
 if(!hasLat||!hasLon||Object.keys(value).length!==base+2||
  typeof value.latitude!=='number'||!Number.isFinite(value.latitude)||Math.abs(value.latitude)>90||
  typeof value.longitude!=='number'||!Number.isFinite(value.longitude)||Math.abs(value.longitude)>180)throw new ServiceError(status);
 return {latitude:value.latitude,longitude:value.longitude};
}
export function parseOrderDeliveryDestination(value:unknown):OrderDeliveryDestination{
 if(!record(value)||Array.isArray(value)||!storeId(value.serviceAreaId))throw new ServiceError(503);
 return {
  serviceAreaId:value.serviceAreaId,
  cityName:trimmedText(value.cityName,100,503),
  serviceAreaName:trimmedText(value.serviceAreaName,100,503),
  address:trimmedText(value.address,240,503),
  recipientName:trimmedText(value.recipientName,100,503),
  ...deliveryPin(value,5,503),
 };
}

export function parseDeliveryDestinationInput(value:unknown,status:number):DeliveryDestinationInput{
 if(!record(value)||Array.isArray(value)||!storeId(value.serviceAreaId))throw new ServiceError(status);
 return {
  serviceAreaId:value.serviceAreaId,
  address:trimmedText(value.address,240,status),
  recipientName:trimmedText(value.recipientName,100,status),
  ...deliveryPin(value,3,status),
 };
}
