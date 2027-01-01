import {useEffect} from 'react';
import {AppState} from 'react-native';
import {type ProductClient,type Session} from '@bthwani/api-client';
import type {CartDraftBook} from '../cart/useCartDraftBook';
import {basketIntentChanged,clearBasketIntent,clearConfirmedBasketIntent,rememberBasketPending} from '../cart/basket-reminder-draft';

// Reconcile the consented snapshot on foreground, including on a new device.
// Only the device that recorded the intent may cancel it after a local edit.
export function BasketReminderMonitor({client,session,scope,book}:{client:ProductClient;session:Session;scope:string;book:CartDraftBook}){
 const {drafts}=book;
 useEffect(()=>{
  if(drafts.owner!==scope)return;
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let lastReconcile=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  function schedule(delay:number){
   if(timer!==undefined)clearTimeout(timer);
   if(live&&active)timer=setTimeout(()=>void refresh(),Math.max(1000,Math.min(delay,60000)));
  }
  async function refresh(){
   if(!active||!live)return;
   const attempt=++generation;
   try{
    const pending=await client.basketReminder(session);
    if(!live||!active||attempt!==generation)return;
    if(!pending){clearConfirmedBasketIntent(scope);schedule(60000);return}
    rememberBasketPending(scope,pending);
    if(basketIntentChanged(scope,pending)){
     const result=await client.cancelBasketReminder(session,pending.id);
     if(!live||!active||attempt!==generation)return;
     clearBasketIntent(scope,pending.requestId);
     if(result.state==='pending')throw new Error('pending');
     schedule(1000);return;
    }
    const remaining=Date.parse(pending.dueAt)-Date.now();
    // Periodic server checks also recover from an inaccurate device clock.
    if(remaining<=0||Date.now()-lastReconcile>=900000){
     const result=await client.reconcileBasketReminder(session,pending.id,pending.items);
     if(!live||!active||attempt!==generation)return;
     lastReconcile=Date.now();
     if(result.state!=='pending'){
      clearBasketIntent(scope,pending.requestId);
      schedule(1000);return;
     }
    }
    schedule(Math.min(remaining>0?remaining:60000,60000));
   }catch{
    if(!live||!active||attempt!==generation)return;
    schedule(60000);
   }
  }
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;
   if(timer!==undefined)clearTimeout(timer);
   if(active)void refresh();
  });
  if(active)void refresh();
  return ()=>{live=false;generation++;sub.remove();if(timer!==undefined)clearTimeout(timer)};
 },[client,session,scope,drafts]);
 return null;
}
