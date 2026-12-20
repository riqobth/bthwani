import type {ClientContext} from '../client-context';
import type {Session,CaptainMaintenanceReminder,UpdateCaptainMaintenanceReminderInput} from '../contracts';
import {ServiceError} from '../service-error';
import {record,storeId} from '../validation/primitives';

function date(v:unknown):v is string{
 if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v)||v<'1900-01-01'||v>'2090-12-31')return false;
 const d=new Date(v+'T00:00:00Z');return Number.isFinite(d.getTime())&&d.toISOString().slice(0,10)===v;
}
function revision(v:unknown):v is number{return typeof v==='number'&&Number.isSafeInteger(v)&&v>=0&&v<Number.MAX_SAFE_INTEGER}
function parse(v:unknown):CaptainMaintenanceReminder{
 if(!record(v)||!storeId(v.captainPersonId)||!revision(v.revision)||(v.nextDue!==null&&!date(v.nextDue))||
  (v.revision===0&&v.nextDue!==null))throw new ServiceError(503);
 return v as CaptainMaintenanceReminder;
}
export function captainMaintenanceReminderOperations({api,headers,writeHeaders,bounded}:ClientContext){
 return {
  captainMaintenanceReminder:(s:Session)=>bounded(async signal=>{
   const r=await api.GET('/captain/maintenance-reminder',{signal,headers:headers(s)});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   return parse(r.data);
  }),
  updateCaptainMaintenanceReminder:(s:Session,body:UpdateCaptainMaintenanceReminderInput)=>bounded(async signal=>{
   if(!revision(body.revision)||(body.nextDue!==null&&!date(body.nextDue)))throw new ServiceError(400);
   const r=await api.PUT('/captain/maintenance-reminder',{signal,headers:writeHeaders(s),body});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const out=parse(r.data);
   if(out.nextDue!==body.nextDue||(out.revision!==body.revision&&out.revision!==body.revision+1))throw new ServiceError(503);
   return out;
  })
 };
}
