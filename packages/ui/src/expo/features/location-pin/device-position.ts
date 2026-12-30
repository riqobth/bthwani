import {localSimulation,syntheticLocation} from '../../development/local-simulation';
import type {DevicePositionSnapshot} from './device-position-types';

// Browsers request permission only after the user selects the location action.
export function requestDevicePosition():Promise<DevicePositionSnapshot|null>{
 if(localSimulation)return Promise.resolve({point:syntheticLocation,timestamp:Date.now(),accuracy:null});
 if(typeof navigator==='undefined'||!navigator.geolocation)return Promise.reject(new Error('unavailable'));
 return new Promise((resolve,reject)=>navigator.geolocation.getCurrentPosition(
  position=>resolve({point:{latitude:position.coords.latitude,longitude:position.coords.longitude},
   timestamp:position.timestamp,accuracy:position.coords.accuracy}),
  error=>error.code===1?resolve(null):reject(new Error('unavailable')),
  {enableHighAccuracy:false,maximumAge:0,timeout:12000},
 ));
}
