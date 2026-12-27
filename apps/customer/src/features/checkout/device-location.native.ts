import * as Location from 'expo-location';
import type {DeviceLocationResult} from './destination-distance';
import {localSimulation,syntheticLocation} from '@bthwani/ui-expo/local-simulation';

export async function getDeviceLocation():Promise<DeviceLocationResult> {
 if(localSimulation)return {status:'located',point:syntheticLocation,accuracy:10};
 try{
  const permission=await Location.requestForegroundPermissionsAsync();
  if(!permission.granted)return {status:'denied'};
  const position=await Location.getCurrentPositionAsync({accuracy:Location.Accuracy.Balanced});
  return {status:'located',point:{latitude:position.coords.latitude,longitude:position.coords.longitude},
   accuracy:position.coords.accuracy};
 }catch{return {status:'unavailable'};}
}
