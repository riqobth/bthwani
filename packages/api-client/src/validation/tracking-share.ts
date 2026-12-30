import {ServiceError} from '../service-error';
import {record,isTimestamp} from './primitives';

export type TrackingShareState={version:number;expiresAt:string|null;active:boolean};
export const validTrackingToken=(token:unknown):token is string=>typeof token==='string'&&/^[0-9a-f]{64}$/.test(token);
export function parseTrackingShareState(v:unknown):TrackingShareState{
 if(!record(v)||Object.keys(v).length!==3||!Number.isSafeInteger(v.version)||Number(v.version)<0||
  typeof v.active!=='boolean'||(v.version===0?(v.expiresAt!==null||v.active):!isTimestamp(v.expiresAt)))throw new ServiceError(503);
 return v as TrackingShareState;
}
