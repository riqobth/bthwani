import {router} from 'expo-router';
import {useCallback} from 'react';
import {Button,EmptyState} from '@bthwani/ui-expo/components';
import {DeliveryBoard,type Client} from '@bthwani/ui-expo/delivery-board';
import type {Session} from '@bthwani/api-client';
import {CustomerSupport} from './CustomerSupport';

export function CustomerSupportPage({orderId,onLogout,fromMore=false}:{orderId?:number;onLogout:()=>void;fromMore?:boolean}){
 const load=useCallback(async(client:Client,session:Session)=>{
  const profile=await client.me(session);
  return [profile.personId];
 },[]);
 const back=()=>router.replace(fromMore?{pathname:'/',params:{account:'1'}}:'/');
 return <DeliveryBoard<number> enrollmentRole="customer" title="دعم الطلبات"
  subtitle="تابع حالات الدعم وإشعاراتها." empty="الدعم غير متاح." load={load} onLogout={onLogout}
  market={()=> <Button variant="ghost" onPress={back}>{fromMore?'العودة إلى إدارة الحساب':'العودة إلى المتاجر'}</Button>}
  render={([personId],_send,_busy,_commit,reader)=>personId?
   <CustomerSupport key={reader.scope+':'+personId+':'+String(orderId)} client={reader.client} session={reader.session} personId={personId} orderId={orderId}/>:
   <EmptyState role="status" title="الدعم غير متاح."/>}/>;
}
