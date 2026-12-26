import * as Location from 'expo-location';
import type {DeviceLocationResult} from './destination-distance';

export async function getDeviceLocation():Promise<DeviceLocationResult> {
 try{
  const permission=await Location.requestForegroundPermissionsAsync();
  if(!permission.granted)return {status:'denied'};
  const position=await Location.getCurrentPositionAsync({accuracy:Location.Accuracy.Balanced});
  return {status:'located',point:{latitude:position.coords.latitude,longitude:position.coords.longitude},
   accuracy:position.coords.accuracy};
 }catch{return {status:'unavailable'};}
}
