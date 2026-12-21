import type { ClientContext } from "../client-context";
import type { Session, RecordVehicleFuelInput, VehicleFuelReport } from "../contracts";
import { ServiceError } from "../service-error";
import { isNonNilUuid, record, storeId, validDraftText } from "../validation/primitives";

const fuels=new Set(["petrol","diesel","other"]);
const types=new Set(["bicycle","motorcycle","car","van"]);
function validDate(value:unknown):value is string{
 if(typeof value!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(value)||value<"1900-01-01")return false;
 const date=new Date(`${value}T00:00:00Z`);
 return Number.isFinite(date.getTime())&&date.toISOString().slice(0,10)===value;
}
function validValues(value:Record<string,unknown>){
 return storeId(value.captainPersonId)&&storeId(value.vehicleRevision)&&typeof value.fuelType==="string"&&fuels.has(value.fuelType)&&
  typeof value.volumeMl==="number"&&Number.isSafeInteger(value.volumeMl)&&value.volumeMl>=1&&value.volumeMl<=1000000000&&
  typeof value.odometerKm==="number"&&Number.isSafeInteger(value.odometerKm)&&value.odometerKm>=0&&value.odometerKm<=10000000&&
  validDate(value.fueledOn)&&typeof value.reference==="string"&&!!value.reference.trim()&&Array.from(value.reference).length<=120&&validDraftText(value.reference);
}
function parseFuel(value:unknown):VehicleFuelReport{
 if(!record(value)||!validValues(value)||!storeId(value.id)||!storeId(value.operatorPersonId)||!isNonNilUuid(value.requestId)||
  typeof value.vehicleType!=="string"||!types.has(value.vehicleType)||typeof value.plateNumber!=="string"||!value.plateNumber||value.plateNumber.length>32||
  typeof value.makeModel!=="string"||!value.makeModel||value.makeModel.length>80||typeof value.recordedAt!=="string"||
  !Number.isFinite(Date.parse(value.recordedAt)))throw new ServiceError(503);
 return value as VehicleFuelReport;
}
export function vehicleFuelOperations({api,headers,bounded}:ClientContext){
 return {
  operatorVehicleFuelReports:(session:Session,before?:number)=>bounded(async signal=>{
   if(before!==undefined&&!storeId(before))throw new ServiceError(400);
   const r=await api.GET("/operator/fleet/vehicle-fuel-reports",{signal,headers:headers(session),params:{query:{before}}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   if(!Array.isArray(r.data)||r.data.length>100)throw new ServiceError(503);
   const rows=r.data.map(parseFuel);
   let cursor=before;
   for(const row of rows){if(cursor!==undefined&&row.id>=cursor)throw new ServiceError(503);cursor=row.id;}
   return rows;
  }),
  recordVehicleFuel:(session:Session,body:RecordVehicleFuelInput)=>bounded(async signal=>{
   if(!record(body)||typeof body.reference!=="string")throw new ServiceError(400);
   const reference=body.reference.trim();
   if(!isNonNilUuid(body.requestId)||!validValues({...body,reference}))throw new ServiceError(400);
   const r=await api.POST("/operator/fleet/vehicle-fuel-reports",{signal,headers:headers(session),body:{...body,reference}});
   if(!r.response.ok)throw new ServiceError(r.response.status);
   const row=parseFuel(r.data);
   if(row.requestId.toLowerCase()!==body.requestId.toLowerCase()||row.captainPersonId!==body.captainPersonId||
    row.vehicleRevision!==body.vehicleRevision||row.fuelType!==body.fuelType||row.volumeMl!==body.volumeMl||
    row.odometerKm!==body.odometerKm||row.fueledOn!==body.fueledOn||row.reference!==reference)throw new ServiceError(503);
   return row;
  })
 };
}
