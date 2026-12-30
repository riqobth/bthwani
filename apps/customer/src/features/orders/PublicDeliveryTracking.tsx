import {useCallback,useState} from 'react';
import {Platform,ScrollView} from 'react-native';
import {productClient,type PublicDeliveryTracking,ServiceError} from '@bthwani/api-client';
import {Body,Button,PageTitle,Stack} from '@bthwani/ui/components';
import {useProductDateTime} from '@bthwani/ui/date-time';
import {usePublicTracking} from '../tracking/usePublicTracking';

export function isPublicDeliveryTrackingPage(){
 return Platform.OS==='web'&&typeof window!=='undefined'&&new URLSearchParams(window.location.search).get('tracking')==='1';
}
const labels={assigned:'أُسند التوصيل',in_transit:'الطلب في الطريق',delivered:'تم التوصيل'} as const;
export function PublicDeliveryTrackingPage(){
 const formatDate=useProductDateTime();
 const [client]=useState(()=>typeof window!=='undefined'?productClient(window.location.origin,window.location.origin,'browser'):undefined);
 const load=useCallback((token:string):Promise<PublicDeliveryTracking>=>{
  if(!client)throw new ServiceError(404);
  return client.publicDeliveryTracking(token);
 },[client]);
 const {result,status,refresh}=usePublicTracking(load);
 return <ScrollView><Stack padding="lg" gap="md">
  <PageTitle>حالة التوصيل المشتركة</PageTitle>
  {result?<><Body emphasis="strong">{labels[result.stage]}</Body><Body color="muted">الرابط صالح حتى {formatDate(result.expiresAt)}</Body></>:
   <Body role="status">{status==='loading'?'جارٍ تحميل حالة التوصيل…':status==='invalid'?'الرابط غير صالح أو انتهت صلاحيته أو أُلغي. اطلب رابطًا جديدًا من صاحب الطلب.':'تعذّر تحديث حالة التوصيل. أعد المحاولة.'}</Body>}
  <Button variant="secondary" onPress={refresh}>تحديث الحالة</Button>
 </Stack></ScrollView>;
}
