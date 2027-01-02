import { parseAssignedVehicle } from './assigned-vehicle-validation';
import { ServiceError } from '../../service-error';
import type {CaptainMissionHistoryPage,CaptainTask,DeliveryAreaSnapshot,StoreCaptain} from './contracts';
import { isTimestamp, record, storeId, trimmedText, validDraftText } from '../../validation/primitives';
import { normalizeDecimalDigits } from '../../validation/integer-input';
import { parseOrderDeliveryDestination } from '../geography/order-delivery-destination-validation';

export function parseStoreCaptain(value:unknown):StoreCaptain{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==3||
  !storeId(value.personId)||typeof value.active!=='boolean'||typeof value.captainActive!=='boolean')throw new ServiceError(503);
 return {personId:value.personId,active:value.active,captainActive:value.captainActive};
}
export function parseStoreCaptains(value:unknown):StoreCaptain[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const rows=value.map(parseStoreCaptain);
 if(new Set(rows.map(c=>c.personId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
export const proofPattern=/^[0-9a-f]{8}$/;

export function parseCaptainMissionHistory(value:unknown,before?:number):CaptainMissionHistoryPage{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==2||
  !Array.isArray(value.items)||value.items.length>20||typeof value.more!=='boolean'||
  value.more&&value.items.length!==20)throw new ServiceError(503);
 let cursor=before??Number.MAX_SAFE_INTEGER+1;
 const items=value.items.map((row:unknown)=>{
  if(!record(row)||Array.isArray(row)||Object.keys(row).length!==3||!storeId(row.orderId)||
   !storeId(row.storeId)||row.orderId>=cursor||typeof row.completedAt!=='string'||
   !Number.isFinite(Date.parse(row.completedAt)))throw new ServiceError(503);
  cursor=row.orderId;
  return {orderId:row.orderId,storeId:row.storeId,completedAt:row.completedAt};
 });
 return {items,more:value.more};
}

// Normalize only typed presentation characters. API payloads still require
// the exact canonical eight-character proof; do not trim or drop characters.
export function parseHandoffProofInput(value:string):string|null{
 const proof=normalizeDecimalDigits(value).replace(/[A-F]/g,letter=>letter.toLowerCase());
 return proofPattern.test(proof)?proof:null;
}
function parseDeliveryAreaSnapshot(value:unknown):DeliveryAreaSnapshot{
 if(!record(value)||Array.isArray(value)||Object.keys(value).length!==3||!storeId(value.serviceAreaId))throw new ServiceError(503);
 return {
  serviceAreaId:value.serviceAreaId,
  cityName:trimmedText(value.cityName,100,503),
  serviceAreaName:trimmedText(value.serviceAreaName,100,503),
 };
}
export function parseTasks(value:unknown):CaptainTask[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const seen=new Set<number>();
 return value.map((v:unknown)=>{
  if(!record(v)||Array.isArray(v)||!storeId(v.orderId)||!storeId(v.storeId)||seen.has(v.orderId)||
     typeof v.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(v.revision)||
     typeof v.stage!=='string'||!['offered','assigned','authorized','picked_up'].includes(v.stage))throw new ServiceError(503);
  const custodyReturn=v.custodyReturnAvailable===true;
  if(v.custodyReturnAvailable!==undefined&&(!custodyReturn||v.stage!=='picked_up'))throw new ServiceError(503);
  const source=v.deliverySource;
  if(source!==undefined&&source!=='bthwani'&&source!=='store')throw new ServiceError(503);
  const hasDeliveryArea=v.deliveryArea!==undefined;
  const hasDeliveryDestination=v.deliveryDestination!==undefined;
  const hasPickup=v.pickupLocation!==undefined;
  const assignedVehicle=parseAssignedVehicle(v.assignedVehicle);
  if(assignedVehicle&&v.stage==='offered')throw new ServiceError(503);
  const hasTargeted=v.targeted!==undefined;
  const hasWindow=v.deliveryWindow!==undefined;
  const window=v.deliveryWindow;
  if(hasWindow&&(!record(window)||Array.isArray(window)||Object.keys(window).length!==2||
   !isTimestamp(window.start)||!isTimestamp(window.end)||Date.parse(window.end)<=Date.parse(window.start)))throw new ServiceError(503);
  const hasCashDue=v.cashDue!==undefined;
  const due=v.cashDue;
  if(hasCashDue&&(!record(due)||Array.isArray(due)||Object.keys(due).length!==2||
   !storeId(due.amountMinor)||typeof due.currency!=='string'||!/^[A-Z]{3}$/.test(due.currency)))throw new ServiceError(503);
  const onTheWayRequest=v.onTheWayRequest;
  if(onTheWayRequest!==undefined&&(typeof onTheWayRequest!=='string'||!onTheWayRequest||onTheWayRequest.trim()!==onTheWayRequest||!validDraftText(onTheWayRequest)||
   Array.from(onTheWayRequest).length>300||v.stage==='offered'||custodyReturn||source!=='bthwani'))throw new ServiceError(503);
  const bindingFields=[v.vehicleId,v.selectionRevision,v.identityRevision];
  const hasBinding=bindingFields.some(field=>field!==undefined);
  if(hasBinding&&(!bindingFields.every(storeId)||(v.stage==='offered'&&!hasTargeted)))throw new ServiceError(503);
  if(hasTargeted&&(v.stage!=='offered'||v.targeted!==true))throw new ServiceError(503);
  if(hasPickup&&v.stage!=='assigned'&&v.stage!=='authorized'&&!custodyReturn)throw new ServiceError(503);
  if(hasDeliveryArea&&v.stage!=='offered')throw new ServiceError(503);
  if(hasDeliveryDestination&&(v.stage==='offered'||custodyReturn))throw new ServiceError(503);
  const expectedKeys=4+Number(onTheWayRequest!==undefined)+Number(source!==undefined)+Number(v.stage==='offered')+Number(v.stage==='picked_up'&&!custodyReturn)+Number(custodyReturn)+Number(hasDeliveryArea)+Number(hasDeliveryDestination)+Number(hasPickup)+Number(hasTargeted)+3*Number(hasBinding)+Number(assignedVehicle!==undefined)+Number(hasCashDue)+Number(hasWindow);
  if(Object.keys(v).length!==expectedKeys)throw new ServiceError(503);
  seen.add(v.orderId);
  const task:CaptainTask={orderId:v.orderId,storeId:v.storeId,revision:v.revision,stage:v.stage as CaptainTask['stage']};
  if(hasWindow&&record(window)&&typeof window.start==='string'&&typeof window.end==='string')
   task.deliveryWindow={start:window.start,end:window.end};
  if(onTheWayRequest!==undefined)task.onTheWayRequest=onTheWayRequest as string;
  if(custodyReturn)task.custodyReturnAvailable=true;
  if(assignedVehicle)task.assignedVehicle=assignedVehicle;
  if(hasCashDue&&record(due))task.cashDue={amountMinor:due.amountMinor as number,currency:due.currency as string};
  if(source!==undefined)task.deliverySource=source;
  if(hasTargeted)task.targeted=true;
  if(hasBinding){
   if(!storeId(v.vehicleId)||!storeId(v.selectionRevision)||!storeId(v.identityRevision))throw new ServiceError(503);
   task.vehicleId=v.vehicleId;task.selectionRevision=v.selectionRevision;task.identityRevision=v.identityRevision;
  }
  if(hasPickup){
   const p=v.pickupLocation;
   if(!record(p)||Array.isArray(p)||Object.keys(p).length!==3)throw new ServiceError(503);
   task.pickupLocation={name:trimmedText(p.name,100,503),city:trimmedText(p.city,100,503),address:trimmedText(p.address,240,503)};
  }
  if(task.stage==='offered'){
   if(!storeId(v.offerSeconds)||v.offerSeconds>2147483647)throw new ServiceError(503);
   task.offerSeconds=v.offerSeconds;
   if(hasDeliveryArea)task.deliveryArea=parseDeliveryAreaSnapshot(v.deliveryArea);
  }
  if(task.stage==='picked_up'&&!custodyReturn){
   if(typeof v.handoffCode!=='string'||!proofPattern.test(v.handoffCode))throw new ServiceError(503);
   task.handoffCode=v.handoffCode;
  }
  if(hasDeliveryDestination)task.deliveryDestination=parseOrderDeliveryDestination(v.deliveryDestination);
  return task;
 });
}
