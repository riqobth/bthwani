import type {StoreBranch,StoreBranchInput,PickupLocation,PickupSelection,CentralPickup} from './contracts';
import { ServiceError } from '../../service-error';
import { isNonNilUuid, record, storeId, trimmedText } from '../../validation/primitives';

function revision(value:unknown, allowZero:boolean){
 return typeof value==='string'&&(allowZero&&value==='0'||/^[1-9][0-9]{0,18}$/.test(value)&&
  (value.length<19||value<='9223372036854775807'));
}
export function validateStoreBranchInput(v:StoreBranchInput){
 if(!record(v)||Object.keys(v).length!==5+Number(v.pickupPublic!==undefined)||!storeId(v.serviceAreaId)||
  v.pickupPublic!==undefined&&typeof v.pickupPublic!=='boolean'||typeof v.enabled!=='boolean'||!revision(v.revision,true))throw new ServiceError(400);
 trimmedText(v.name,100,400);
 trimmedText(v.address,240,400);
 return v;
}
export function parseStoreBranch(v:unknown,store:number):StoreBranch{
 if(!record(v)||Object.keys(v).length!==11||typeof v.pickupPublic!=='boolean'||!isNonNilUuid(v.id)||v.storeId!==store||!storeId(v.serviceAreaId)||
  typeof v.enabled!=='boolean'||typeof v.areaActive!=='boolean'||!revision(v.revision,false))throw new ServiceError(503);
 trimmedText(v.name,100,503);
 trimmedText(v.address,240,503);
 trimmedText(v.serviceAreaName,100,503);
 trimmedText(v.cityName,100,503);
 return v as unknown as StoreBranch;
}
export function parseStoreBranches(v:unknown,store:number){
 if(!Array.isArray(v)||v.length>30)throw new ServiceError(503);
 const out=v.map(row=>parseStoreBranch(row,store));
 if(new Set(out.map(row=>row.id)).size!==out.length)throw new ServiceError(503);
 return out;
}

export function parsePickupSelection(v:unknown,status:number):PickupSelection{
 if(!record(v)||Object.keys(v).length!==2||!isNonNilUuid(v.branchId)||typeof v.revision!=='string'||!revision(v.revision,false))throw new ServiceError(status);
 return {branchId:v.branchId.toLowerCase(),revision:v.revision};
}
export function parseCentralPickup(v:unknown,status:number):CentralPickup{
 if(!record(v)||Array.isArray(v)||Object.keys(v).length!==3)throw new ServiceError(status);
 return {name:trimmedText(v.name,100,status),city:trimmedText(v.city,80,status),address:trimmedText(v.address,240,status)};
}
export function parsePickupLocation(v:unknown):PickupLocation{
 if(!record(v)||Object.keys(v).length!==6)throw new ServiceError(503);
 const choice=parsePickupSelection({branchId:v.branchId,revision:v.revision},503);
 return {...choice,name:trimmedText(v.name,100,503),address:trimmedText(v.address,240,503),
  cityName:trimmedText(v.cityName,100,503),serviceAreaName:trimmedText(v.serviceAreaName,100,503)};
}
export function parsePickupLocations(v:unknown){
 if(!Array.isArray(v)||v.length>30)throw new ServiceError(503);
 const rows=v.map(parsePickupLocation);
 if(new Set(rows.map(row=>row.branchId)).size!==rows.length)throw new ServiceError(503);
 return rows;
}
