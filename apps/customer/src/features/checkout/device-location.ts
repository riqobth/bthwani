import type {DeviceLocationResult} from './destination-distance';
import {localSimulation,syntheticLocation} from '@bthwani/ui-expo/local-simulation';

// The browser requests permission only after the Customer presses the check button.
export function getDeviceLocation():Promise<DeviceLocationResult> {
 if(localSimulation)return Promise.resolve({status:'located',point:syntheticLocation,accuracy:10});
 if(typeof navigator==='undefined'||!navigator.geolocation)return Promise.resolve({status:'unavailable'});
 return new Promise(resolve=>{
  navigator.geolocation.getCurrentPosition(
   position=>resolve({status:'located',point:{latitude:position.coords.latitude,longitude:position.coords.longitude},
    accuracy:position.coords.accuracy}),
   error=>resolve({status:error.code===1?'denied':'unavailable'}),
   {enableHighAccuracy:false,timeout:12000,maximumAge:0}
  );
 });
}
