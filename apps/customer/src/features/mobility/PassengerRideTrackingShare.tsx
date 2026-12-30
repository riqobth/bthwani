import {useCallback} from 'react';
import type {ChangePassengerRideTracking,ProductClient,Ride,Session} from '@bthwani/api-client';
import {Body,Card} from '@bthwani/ui/components';
import {TrackingShareControls} from '../tracking/TrackingShareControls';

export function PassengerRideTrackingShare({client,session,ride,disabled}:{
 client:ProductClient;session:Session;ride:Ride;disabled:boolean;
}){
 const load=useCallback(()=>client.customerPassengerRideTracking(session,ride.id),[client,session,ride.id]);
 const change=useCallback((input:ChangePassengerRideTracking)=>client.changeCustomerPassengerRideTracking(session,ride.id,input),[client,session,ride.id]);
 return <TrackingShareControls load={load} change={change}
  createCommand={(expectedVersion,token)=>({action:'create',expectedVersion,token,rideRevision:ride.revision,
   pickupAddress:ride.pickupAddress,dropoffAddress:ride.dropoffAddress,intermediateAddress:ride.intermediateStop?.address??null})}
  revokeCommand={expectedVersion=>({action:'revoke',expectedVersion})}
  disabled={disabled} canCreate={['assigned','arrived','in_progress'].includes(ride.status)&&ride.captainPersonId!=null}
  query="rideTracking" title="مشاركة تتبع الرحلة" reviewKey={ride.revision}
  description="يمكن لأي شخص لديه الرابط رؤية حالة الرحلة وعناوين الانطلاق والوقفة والوجهة المخططة إن وُجدت. ينتهي الرابط بعد ساعة أو عند انتهاء الرحلة، ويمكنك إلغاؤه."
  disclosure={<Card gap="xs" padding="sm">
   <Body emphasis="strong">راجع ما سيظهر للمستلم</Body>
   <Body>الانطلاق المخطط · {ride.pickupAddress}</Body>
   {ride.intermediateStop ? <Body>الوقفة الوسيطة · {ride.intermediateStop.address}</Body> : null}
   <Body>الوجهة المخططة · {ride.dropoffAddress}</Body>
   <Body color="muted">تظهر حالة الرحلة والعناوين حتى انتهاء الرابط أو إلغائه. إنشاء رابط بديل يبطل السابق.</Body>
  </Card>}/>;
}
