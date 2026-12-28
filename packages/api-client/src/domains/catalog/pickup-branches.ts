import {ServiceError} from '../../service-error';
import {isNonNilUuid} from '../../validation/primitives';

export function parsePickupBranches(central:unknown,branches:unknown):{centralPickup:boolean;pickupBranchIds:string[]}{
 if(typeof central!=='boolean'||!Array.isArray(branches)||branches.length>30||
  branches.some(id=>!isNonNilUuid(id)||id!==id.toLowerCase())||new Set(branches).size!==branches.length)
  throw new ServiceError(503);
 return {centralPickup:central,pickupBranchIds:branches as string[]};
}
