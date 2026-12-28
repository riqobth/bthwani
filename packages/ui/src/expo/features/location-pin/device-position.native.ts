import * as Location from 'expo-location';
import type {StoreDiscoveryPoint} from '@bthwani/api-client';
import {localSimulation,syntheticLocation} from '../../development/local-simulation';

export async function requestDevicePosition():Promise<StoreDiscoveryPoint|null>{
 if(localSimulation)return syntheticLocation;
 const permission=await Location.requestForegroundPermissionsAsync();
 if(!permission.granted)return null;
 let timer:ReturnType<typeof setTimeout>|undefined;
 try{
  const position=await Promise.race([
   Location.getCurrentPositionAsync({accuracy:Location.Accuracy.Balanced}),
   new Promise<never>((_,reject)=>{timer=setTimeout(()=>reject(new Error('timeout')),12000)}),
  ]);
  return {latitude:position.coords.latitude,longitude:position.coords.longitude};
 }finally{if(timer)clearTimeout(timer)}
}
