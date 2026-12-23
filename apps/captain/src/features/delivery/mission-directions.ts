import type {CaptainTask} from '@bthwani/api-client';

// Only the address needed for the current custody stage leaves the app.
export function missionDestination(task:CaptainTask):string|undefined {
 if(task.stage==='authorized'&&task.pickupLocation){
  const {address,city}=task.pickupLocation;
  return [address,city].filter(Boolean).join('، ');
 }
 if(task.stage==='picked_up'&&task.deliveryDestination){
  const {address,serviceAreaName,cityName,latitude,longitude}=task.deliveryDestination;
  if(latitude!=null && longitude!=null)return `${latitude},${longitude}`;
  return [address,serviceAreaName,cityName].filter(Boolean).join('، ');
 }
 return undefined;
}

export function directionsUrl(destination:string):string {
 return 'https://www.google.com/maps/dir/?api=1&destination='+encodeURIComponent(destination);
}
