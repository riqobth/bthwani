import {router} from 'expo-router';
import {useCallback} from 'react';
import {Button} from '@bthwani/ui-expo/components';
import {DeliveryBoard,type Client} from '@bthwani/ui-expo/delivery-board';
import type {Session} from '@bthwani/api-client';
import {CustomerEnterpriseRequests} from './CustomerEnterpriseRequests';

export function CustomerEnterprisePage({onLogout}:{onLogout:()=>void}) {
 const load=useCallback(async(client:Client,session:Session)=>{
  const profile=await client.me(session);
  return [profile.personId];
 },[]);
 return <DeliveryBoard<number> enrollmentRole="customer" title="طلبات الخدمات المؤسسية"
  subtitle="اطلب خدمة، أرسل مستنداتها وراجع عرض السعر." empty="الخدمة غير متاحة."
  load={load} onLogout={onLogout}
  market={()=> <Button variant="ghost" onPress={()=>router.replace('/')}>العودة إلى المتاجر</Button>}
  render={([person],_send,_busy,_commit,reader)=>person&&reader.scope?
   <CustomerEnterpriseRequests key={`${reader.scope}:${person}`} client={reader.client}
    session={reader.session} scope={reader.scope} person={person}/>:null}/>;
}
