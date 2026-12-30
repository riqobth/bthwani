import type {DevicePositionSnapshot} from '@bthwani/ui/device-position-types';
import {freshDevicePosition} from '@bthwani/ui/device-position-types';

export function captainSafetyLocationLink(snapshot:DevicePositionSnapshot,now:number):string|undefined{
 if(!freshDevicePosition(snapshot,now))return undefined;
 const lat=snapshot.point.latitude.toFixed(5),lon=snapshot.point.longitude.toFixed(5);
 return `https://www.openstreetmap.org/?mlat=${lat}&mlon=${lon}#map=17/${lat}/${lon}`;
}
