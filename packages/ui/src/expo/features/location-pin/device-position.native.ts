import * as Location from 'expo-location';
import {localSimulation,syntheticLocation} from '../../development/local-simulation';
import type {DevicePositionSnapshot} from './device-position-types';

export async function requestDevicePosition():Promise<DevicePositionSnapshot|null>{
 if(localSimulation)return {point:syntheticLocation,timestamp:Date.now(),accuracy:null};
 const permission=await Location.requestForegroundPermissionsAsync();
 if(!permission.granted)return null;
 let timer:ReturnType<typeof setTimeout>|undefined;
 try{
  const position=await Promise.race([
   Location.getCurrentPositionAsync({accuracy:Location.Accuracy.Balanced}),
   new Promise<never>((_,reject)=>{timer=setTimeout(()=>reject(new Error('timeout')),12000)}),
  ]);
  return {point:{latitude:position.coords.latitude,longitude:position.coords.longitude},
   timestamp:position.timestamp,accuracy:position.coords.accuracy};
 }finally{if(timer)clearTimeout(timer)}
}
