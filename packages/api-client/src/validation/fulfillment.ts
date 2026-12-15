import { ServiceError } from '../service-error';
import type { CaptainTask,StoreCaptain } from '../contracts';
import { record,storeId } from './primitives';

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
export function parseTasks(value:unknown):CaptainTask[]{
 if(!Array.isArray(value))throw new ServiceError(503);
 const seen=new Set<number>();
 return value.map((v:unknown)=>{
  if(!record(v)||!storeId(v.orderId)||!storeId(v.storeId)||seen.has(v.orderId)||
     typeof v.revision!=='string'||!/^[1-9][0-9]{0,18}$/.test(v.revision)||
     typeof v.stage!=='string'||!['offered','assigned','authorized','picked_up'].includes(v.stage)||
     Object.keys(v).length!==((v.stage==='picked_up'||v.stage==='offered')?5:4))throw new ServiceError(503);
  seen.add(v.orderId);
  const task:CaptainTask={orderId:v.orderId,storeId:v.storeId,revision:v.revision,stage:v.stage as CaptainTask['stage']};
  if(task.stage==='offered'){
   if(!storeId(v.offerSeconds)||v.offerSeconds>2147483647)throw new ServiceError(503);
   task.offerSeconds=v.offerSeconds;
  }
  if(task.stage==='picked_up'){
   if(typeof v.handoffCode!=='string'||!proofPattern.test(v.handoffCode))throw new ServiceError(503);
   task.handoffCode=v.handoffCode;
  }
  return task;
 });
}
