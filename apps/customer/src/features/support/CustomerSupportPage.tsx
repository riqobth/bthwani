import {router} from 'expo-router';
import {useCallback} from 'react';
import {Button,EmptyState} from '@bthwani/ui/components';
import {DeliveryBoard,type Client} from '@bthwani/ui/delivery-board';
import type {Session} from '@bthwani/api-client';
import {CustomerSupport} from './CustomerSupport';

export function CustomerSupportPage({orderId,rideId,rideSafety=false,caseId,warrantyItemId,productOffer,onLogout,fromMore=false,fromNotifications=false}:{orderId?:number;rideId?:number;rideSafety?:boolean;caseId?:number;warrantyItemId?:number;productOffer?:{storeId:number;offerId:number};onLogout:()=>void;fromMore?:boolean;fromNotifications?:boolean}){
 const load=useCallback(async(client:Client,session:Session)=>{
  const profile=await client.me(session);
  return [profile.personId];
 },[]);
 const back=()=>router.replace(fromNotifications?{pathname:'/',params:{account:'1',accountSection:'offerAlerts'}}:rideId?{pathname:'/',params:{rides:'1'}}:fromMore?{pathname:'/',params:{account:'1'}}:'/');
 return <DeliveryBoard<number> enrollmentRole="customer" title={productOffer?"بلاغ بيانات المنتج":rideId?"دعم الرحلة":"دعم الطلبات"}
  subtitle="تابع حالات الدعم وإشعاراتها." empty="الدعم غير متاح." load={load} onLogout={onLogout}
  renderWorkspace={()=> <Button variant="ghost" onPress={back}>{fromNotifications?'العودة إلى الإشعارات':rideId?'العودة إلى الرحلات':fromMore?'العودة إلى إدارة الحساب':'العودة إلى المتاجر'}</Button>}
  render={([personId],_send,_busy,_commit,reader)=>personId?
   <CustomerSupport key={reader.scope+':'+personId+':'+String(orderId)+':'+String(rideId)+':'+String(caseId)+':'+String(warrantyItemId)} client={reader.client} session={reader.session} personId={personId} orderId={orderId} rideId={rideId} rideSafety={rideSafety} initialCaseId={caseId} warrantyItemId={warrantyItemId} productOffer={productOffer}/>:
   <EmptyState role="status" title="الدعم غير متاح."/>}/>;
}
