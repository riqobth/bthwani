import {router} from 'expo-router';
import {useCallback} from 'react';
import {Button,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {DeliveryBoard,type Client} from '@bthwani/ui-expo/delivery-board';
import type {Session} from '@bthwani/api-client';
import {GlobalShoppingScreen} from './GlobalShoppingScreen';

export function CustomerShoppingPage({onLogout}:{onLogout:()=>void}){
 const load=useCallback(async(client:Client,session:Session)=>{
  const profile=await client.me(session);return [profile.personId];
 },[]);
 return <DeliveryBoard<number> enrollmentRole="customer" title="الشراء من المواقع العالمية"
  subtitle="أرسل رابط المنتج وراجع العرض قبل الموافقة." empty="الخدمة غير متاحة."
  load={load} onLogout={onLogout}
  workspacePage showRefresh={false}
  workspaceHeader={<Stack gap="xs" alignItems="flex-start">
   <Button variant="ghost" compact touchTarget onPress={()=>router.replace('/')}>العودة إلى المتاجر</Button>
   <SectionTitle>الشراء من المواقع العالمية</SectionTitle>
  </Stack>}
  render={([person],_send,_busy,_commit,reader)=>person&&reader.scope?
   <GlobalShoppingScreen key={`${reader.scope}:${person}`} client={reader.client}
    session={reader.session} scope={reader.scope} person={person}/>:null}/>;
}
