import type {ClientContext} from '../client-context';
import type {Session,MaintenanceSchedule,MaintenanceScheduleInput} from '../contracts';
import {ServiceError} from '../service-error';
import {isNonNilUuid,record,storeId,validDraftText} from '../validation/primitives';

const categories=new Set(['service','repair','tyres','other']);
const vehicles=new Set(['bicycle','motorcycle','car','van']);
function date(v:unknown):v is string{
 if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v)||v<'1900-01-01')return false;
 const d=new Date(v+'T00:00:00Z');return Number.isFinite(d.getTime())&&d.toISOString().slice(0,10)===v;
}
function days(v:unknown):v is number{return typeof v==='number'&&Number.isInteger(v)&&v>=1&&v<=3650}
export function validMaintenanceScheduleInput(v:unknown):v is MaintenanceScheduleInput{
 if(!record(v)||!isNonNilUuid(v.requestId))return false;
 if(v.action==='create')return Object.keys(v).length===7&&storeId(v.captainPersonId)&&storeId(v.vehicleRevision)&&
  typeof v.category==='string'&&categories.has(v.category)&&days(v.intervalDays)&&date(v.nextDue)&&v.nextDue<='2090-12-31';
 if(v.action==='pause'||v.action==='resume')return Object.keys(v).length===4&&storeId(v.scheduleId)&&storeId(v.revision);
 if(v.action==='complete')return Object.keys(v).length===5&&storeId(v.scheduleId)&&storeId(v.revision)&&storeId(v.maintenanceId);
 return false;
}
function parse(v:unknown):MaintenanceSchedule{
 if(!record(v)||!storeId(v.id)||!storeId(v.captainPersonId)||!storeId(v.vehicleRevision)||!storeId(v.revision)||
  !days(v.intervalDays)||!date(v.nextDue)||typeof v.active!=='boolean'||
  typeof v.category!=='string'||!categories.has(v.category)||typeof v.vehicleType!=='string'||!vehicles.has(v.vehicleType)||
  typeof v.plateNumber!=='string'||!v.plateNumber||Array.from(v.plateNumber).length>32||!validDraftText(v.plateNumber)||
  typeof v.makeModel!=='string'||!v.makeModel||Array.from(v.makeModel).length>80||!validDraftText(v.makeModel)||
  (v.lastMaintenanceId!==undefined&&!storeId(v.lastMaintenanceId)))throw new ServiceError(503);
 return v as MaintenanceSchedule;
}
export function maintenanceScheduleOperations({api,headers,bounded}:ClientContext){
 return {
  operatorMaintenanceSchedules:(s:Session,before?:number)=>bounded(async signal=>{
   if(before!==undefined&&!storeId(before))throw new ServiceError(400);
   const r=await api.GET('/operator/fleet/maintenance-schedules',{signal,headers:headers(s),params:{query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>100)throw new ServiceError(503);
   const rows=r.data.map(parse);
   if(new Set(rows.map(x=>x.id)).size!==rows.length||rows.some(x=>before!==undefined&&x.id>=before))throw new ServiceError(503);
   return rows;
  }),
  commandMaintenanceSchedule:(s:Session,body:MaintenanceScheduleInput)=>bounded(async signal=>{
   if(!validMaintenanceScheduleInput(body))throw new ServiceError(400);
   const r=await api.POST('/operator/fleet/maintenance-schedules',{signal,headers:headers(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const out=parse(r.data);
   if(body.action==='create'?(out.captainPersonId!==body.captainPersonId||out.vehicleRevision!==body.vehicleRevision||
    out.category!==body.category||out.intervalDays!==body.intervalDays||out.nextDue!==body.nextDue||!out.active||out.revision!==1):
    (out.id!==body.scheduleId||out.revision!==Number(body.revision)+1||
     (body.action==='pause'&&out.active)||(body.action==='resume'&&!out.active)||
     (body.action==='complete'&&out.lastMaintenanceId!==body.maintenanceId)))throw new ServiceError(503);
   return out;
  })
 };
}
