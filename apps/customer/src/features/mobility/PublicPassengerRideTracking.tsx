import {useCallback,useState} from 'react';
import {Platform,ScrollView} from 'react-native';
import {productClient,type PublicPassengerRideTracking,ServiceError} from '@bthwani/api-client';
import {Body,Button,PageTitle,Stack} from '@bthwani/ui/components';
import {useProductDateTime} from '@bthwani/ui/date-time';
import {usePublicTracking} from '../tracking/usePublicTracking';

export function isPublicPassengerRideTrackingPage(){
 return Platform.OS==='web'&&typeof window!=='undefined'&&new URLSearchParams(window.location.search).get('rideTracking')==='1';
}
const labels={assigned:'تم قبول الرحلة',arrived:'وصل الكابتن',in_progress:'الرحلة جارية'} as const;
export function PublicPassengerRideTrackingPage(){
 const formatDate=useProductDateTime();
 const [client]=useState(()=>typeof window!=='undefined'?productClient(window.location.origin,window.location.origin,'browser'):undefined);
 const load=useCallback((token:string):Promise<PublicPassengerRideTracking>=>{
  if(!client)throw new ServiceError(404);
  return client.publicPassengerRideTracking(token);
 },[client]);
 const {result,status,refresh}=usePublicTracking(load);
 return <ScrollView><Stack padding="lg" gap="md">
  <PageTitle>رحلة الركاب المشتركة</PageTitle>
  {result?<><Body emphasis="strong">{labels[result.status]}</Body>
   <Body>الانطلاق المخطط · {result.pickupAddress}</Body>
   {result.intermediateAddress ? <Body>الوقفة الوسيطة · {result.intermediateAddress}</Body> : null}
   <Body>الوجهة المخططة · {result.dropoffAddress}</Body>
   <Body color="muted">الرابط صالح حتى {formatDate(result.expiresAt)}</Body></>:
   <Body role="status">{status==='loading'?'جارٍ تحميل حالة الرحلة…':status==='invalid'?'الرابط غير صالح أو انتهت صلاحيته أو أُلغي. اطلب رابطًا جديدًا من صاحب الرحلة.':'تعذّر تحديث حالة الرحلة. أعد المحاولة.'}</Body>}
  <Button variant="secondary" onPress={refresh}>تحديث الحالة</Button>
 </Stack></ScrollView>;
}
