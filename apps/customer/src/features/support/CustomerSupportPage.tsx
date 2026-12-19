import {router} from 'expo-router';
import {useCallback} from 'react';
import {Button,EmptyState} from '@bthwani/ui-expo/components';
import {DeliveryBoard,type Client} from '@bthwani/ui-expo/delivery-board';
import type {Session} from '@bthwani/api-client';
import {CustomerSupport} from './CustomerSupport';

export function CustomerSupportPage({orderId,onLogout}:{orderId?:number;onLogout:()=>void}){
 const load=useCallback(async(client:Client,session:Session)=>{
  await client.supportCases(session);
  return [true];
 },[]);
 const back=()=>router.replace('/');
 return <DeliveryBoard<boolean> enrollmentRole="customer" title="دعم الطلبات"
  subtitle="تابع حالات الدعم وإشعاراتها." empty="الدعم غير متاح." load={load} onLogout={onLogout}
  market={()=> <Button variant="ghost" onPress={back}>العودة إلى المتاجر</Button>}
  render={([ready],_send,_busy,_commit,reader)=>ready?
   <CustomerSupport key={reader.scope+String(orderId)} client={reader.client} session={reader.session} orderId={orderId}/>:
   <EmptyState role="status" title="الدعم غير متاح."/>}/>;
}
