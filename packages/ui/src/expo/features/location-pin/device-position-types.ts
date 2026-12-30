import type {StoreDiscoveryPoint} from '@bthwani/api-client';

export type DevicePositionSnapshot={point:StoreDiscoveryPoint;timestamp:number;accuracy:number|null};

export function freshDevicePosition(snapshot:DevicePositionSnapshot,now:number):boolean{
 const {point,timestamp,accuracy}=snapshot;
 return Number.isFinite(point.latitude)&&Math.abs(point.latitude)<=90&&
  Number.isFinite(point.longitude)&&Math.abs(point.longitude)<=180&&
  Number.isFinite(timestamp)&&timestamp>0&&timestamp<=now+5000&&now-timestamp<=60000&&
  (accuracy===null||Number.isFinite(accuracy)&&accuracy>=0);
}
