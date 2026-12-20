import type { ClientContext } from "../client-context";
import type { Session, RecordVehicleMaintenanceInput, VehicleMaintenanceRecord } from "../contracts";
import { ServiceError } from "../service-error";
import { isNonNilUuid, record, storeId, validDraftText } from "../validation/primitives";

const categories=new Set(["service","repair","tyres","other"]);
const vehicleTypes=new Set(["bicycle","motorcycle","car","van"]);
function validDate(value:unknown):value is string{
 if(typeof value!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(value)||value<"1900-01-01")return false;
 const date=new Date(`${value}T00:00:00Z`);
 return Number.isFinite(date.getTime())&&date.toISOString().slice(0,10)===value;
}
function parseMaintenance(value:unknown):VehicleMaintenanceRecord{
 if(!record(value)||!storeId(value.id)||!storeId(value.captainPersonId)||!storeId(value.operatorPersonId)||
  !storeId(value.vehicleRevision)||!isNonNilUuid(value.requestId)||typeof value.category!=="string"||!categories.has(value.category)||
  typeof value.vehicleType!=="string"||!vehicleTypes.has(value.vehicleType)||typeof value.plateNumber!=="string"||
  !value.plateNumber||value.plateNumber.length>32||typeof value.makeModel!=="string"||!value.makeModel||value.makeModel.length>80||
  !validDate(value.completedOn)||typeof value.notes!=="string"||!value.notes.trim()||Array.from(value.notes).length>500||
  !validDraftText(value.notes)||typeof value.recordedAt!=="string"||!Number.isFinite(Date.parse(value.recordedAt)))throw new ServiceError(503);
 return value as VehicleMaintenanceRecord;
}
export function vehicleMaintenanceOperations({api,headers,bounded}:ClientContext){
 return {
  operatorVehicleMaintenance:(session:Session,before?:number)=>bounded(async signal=>{
   if(before!==undefined&&!storeId(before))throw new ServiceError(400);
   const r=await api.GET("/operator/fleet/vehicle-maintenance",{signal,headers:headers(session),params:{query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>100)throw new ServiceError(503);
   const rows=r.data.map(parseMaintenance);
   if(new Set(rows.map(row=>row.id)).size!==rows.length||rows.some(row=>row.id===before))throw new ServiceError(503);
   return rows;
  }),
  recordVehicleMaintenance:(session:Session,body:RecordVehicleMaintenanceInput)=>bounded(async signal=>{
   const notes=body.notes.trim();
   if(!isNonNilUuid(body.requestId)||!storeId(body.captainPersonId)||!storeId(body.vehicleRevision)||
    !categories.has(body.category)||!validDate(body.completedOn)||!notes||Array.from(notes).length>500||!validDraftText(notes))throw new ServiceError(400);
   const r=await api.POST("/operator/fleet/vehicle-maintenance",{signal,headers:headers(session),body:{...body,notes}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const row=parseMaintenance(r.data);
   if(row.requestId.toLowerCase()!==body.requestId.toLowerCase()||row.captainPersonId!==body.captainPersonId||
    row.vehicleRevision!==body.vehicleRevision||row.category!==body.category||row.completedOn!==body.completedOn||row.notes!==notes)throw new ServiceError(503);
   return row;
  })
 };
}
