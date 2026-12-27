import type {StoreDiscoveryPoint} from '@bthwani/api-client';
import {localSimulation,syntheticLocation} from '../../development/local-simulation';

// Browsers request permission only after the user selects the location action.
export function requestDevicePosition():Promise<StoreDiscoveryPoint|null>{
 if(localSimulation)return Promise.resolve(syntheticLocation);
 if(typeof navigator==='undefined'||!navigator.geolocation)return Promise.reject(new Error('unavailable'));
 return new Promise((resolve,reject)=>navigator.geolocation.getCurrentPosition(
  position=>resolve({latitude:position.coords.latitude,longitude:position.coords.longitude}),
  error=>error.code===1?resolve(null):reject(new Error('unavailable')),
  {enableHighAccuracy:false,maximumAge:0,timeout:12000},
 ));
}
