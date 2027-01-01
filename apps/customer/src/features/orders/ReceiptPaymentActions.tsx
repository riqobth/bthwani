import {useEffect,useState} from 'react';
import {router} from 'expo-router';
import type {ProductClient,Session,Order} from '@bthwani/api-client';
import {Button,Stack} from '@bthwani/ui/components';
import {canPayOrder} from './order-action';
import {useOrderActions} from './useOrderActions';
import {OrderActionRecovery} from './OrderActionRecovery';
import {OrderWalletReview} from './OrderWalletReview';

export function ReceiptPaymentActions({client,session,scope,order,busy,onRefresh}:{
 client:ProductClient;session:Session;scope:string;order:Order;busy:boolean;onRefresh:()=>void
}){
 const actions=useOrderActions(client,session,scope);
 const [review,setReview]=useState(false);
 useEffect(()=>{
  if(actions.version>0)onRefresh();
 },[actions.version,onRefresh]);
 const pending=actions.commands.some(command=>command.orderId===order.id);
 return <Stack gap="sm">
  <OrderActionRecovery client={client} session={session} actions={actions} busy={busy||actions.busy}
   onReceipt={id=>id===order.id?onRefresh():router.replace({pathname:'/',params:{order:String(id)}})}/>
  {canPayOrder(order)&&!pending?(review?
   <OrderWalletReview key={order.revision} client={client} session={session} order={order} busy={busy||actions.busy}
    onBack={()=>setReview(false)} onConfirm={()=>{setReview(false);actions.start(order,'pay')}}/>:
   <Button variant="primary" disabled={busy||actions.busy||!actions.ready} onPress={()=>setReview(true)}>الدفع بالمحفظة</Button>
  ):null}
 </Stack>;
}
