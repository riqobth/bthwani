import {useEffect,useState} from 'react';
import {AppState} from 'react-native';
import type {ProductClient,Session} from '@bthwani/api-client';
import {hasUnreadNotification} from '@bthwani/ui/notification-unread';

export function useMerchantNotifications(client:ProductClient|null,session:Session|null,storeId:number|undefined){
 const [result,setResult]=useState<{client:ProductClient;session:Session;storeId:number;unread:boolean}>();
 useEffect(()=>{
  if(!client||!session||storeId===undefined){setResult(undefined);return}
  const api=client,identity=session,store=storeId;
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function poll(){
   const attempt=++generation;
   const results=await Promise.allSettled([
    hasUnreadNotification<number>(async before=>{
     const p=await api.listMerchantOrderAttentionNotifications(identity,store,before);
     const next=p.more?p.items.at(-1)?.id:undefined;
     if(p.more&&next===undefined)throw new Error('Invalid cursor');
     return {items:p.items,next:next??null};
    }),
    hasUnreadNotification<number>(async before=>{
     const p=await api.listMerchantReservationNotifications(identity,store,before);
     const next=p.more?p.items.at(-1)?.id:undefined;
     if(p.more&&next===undefined)throw new Error('Invalid cursor');
     return {items:p.items,next:next??null};
    }),
    hasUnreadNotification<number>(async before=>{
     const p=await api.inquiryNotifications(identity,store,before);
     const next=p.more?p.items.at(-1)?.id:undefined;
     if(p.more&&next===undefined)throw new Error('Invalid cursor');
     return {items:p.items,next:next??null};
    }),
    hasUnreadNotification<number>(async before=>{
     const p=await api.reorderNotifications(identity,store,before);
     return {items:p.items,next:p.next};
    }),
    hasUnreadNotification<string>(async after=>{
     const p=await api.lotExpiryAlerts(identity,store,after);
     return {items:p.items,next:p.next};
    }),
    Promise.resolve().then(()=>api.messageNotifications(identity,store)).then(p=>p.items.length>0),
   ]);
   if(live&&active&&attempt===generation){
    setResult({client:api,session:identity,storeId:store,unread:results.some(r=>r.status==='fulfilled'&&r.value)});
    timer=setTimeout(()=>void poll(),30000);
   }
  }
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;clearTimeout(timer);setResult(undefined);
   if(active)void poll();
  });
  if(active)void poll();
  return ()=>{live=false;generation++;clearTimeout(timer);sub.remove()};
 },[client,session,storeId]);
 return result?.client===client&&result.session===session&&result.storeId===storeId?result.unread:false;
}
