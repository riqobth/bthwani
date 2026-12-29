import {useEffect,useRef,useState} from 'react';
import {AppState} from 'react-native';
import {ServiceError,type BasketReminder,type BasketReminderItem,type ProductClient,type Session} from '@bthwani/api-client';
import {Body,Button,Card} from '@bthwani/ui/components';
import type {CartDraftBook} from '../cart/useCartDraftBook';
import {basketIntentChanged,clearBasketIntent,clearConfirmedBasketIntent,rememberBasketPending} from '../cart/basket-reminder-draft';

// Reconcile the consented snapshot on foreground, including on a new device.
// Only the device that recorded the intent may cancel it after a local edit.
export function BasketReminderMonitor({client,session,scope,book,onOpen}:{client:ProductClient;session:Session;scope:string;book:CartDraftBook;onOpen:(items:BasketReminderItem[],id:number)=>void}){
 const {drafts}=book;
 const [notice,setNotice]=useState<BasketReminder>();
 const [error,setError]=useState(false);
 const access=useRef(0),opening=useRef(false);
 useEffect(()=>{
  if(drafts.owner!==scope)return;
  let live=true,active=AppState.currentState!=='background'&&AppState.currentState!=='inactive',generation=0;
  let first=true,previous:number|undefined,lastReconcile=0;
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
    if(first||(previous!==undefined&&previous!==pending?.id)){
     void client.basketReminderHistory(session).then(page=>{
      if(live&&active&&attempt===generation){first=false;setNotice(page.items.find(item=>!item.read))}
     },()=>{});
    }
    previous=pending?.id;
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
      clearBasketIntent(scope,pending.requestId);previous=undefined;first=true;
      schedule(1000);return;
     }
    }
    schedule(Math.min(remaining>0?remaining:60000,60000));
   }catch(error){
    if(!live||!active||attempt!==generation)return;
    if(error instanceof ServiceError&&[401,403,404].includes(error.status))setNotice(undefined);
    schedule(60000);
   }
  }
  const sub=AppState.addEventListener('change',state=>{
   active=state==='active';generation++;access.current++;opening.current=false;
   setNotice(undefined);setError(false);first=true;
   if(timer!==undefined)clearTimeout(timer);
   if(active)void refresh();
  });
  if(active)void refresh();
  return ()=>{live=false;generation++;access.current++;opening.current=false;sub.remove();if(timer!==undefined)clearTimeout(timer)};
 },[client,session,scope,drafts]);
 async function open(){
  if(!notice||opening.current)return;
  const epoch=access.current;opening.current=true;setError(false);
  try{
   const receipt=await client.readBasketReminder(session,notice.id);
   if(epoch!==access.current)return;
   setNotice(undefined);onOpen(receipt.items,receipt.id);
  }catch{if(epoch===access.current)setError(true)}
  finally{if(epoch===access.current)opening.current=false}
 }
 return notice?<Card gap="sm" padding="md">
  <Body emphasis="strong">تذكير سلتك</Body>
  <Body>يمكنك مراجعة الأصناف بأسعارها وتوفرها الحاليين.</Body>
  {error?<Body role="alert">تعذّر تأكيد فتح التذكير. أعد المحاولة.</Body>:null}
  <Button variant="secondary" onPress={()=>void open()}>فتح السلة المذكّرة</Button>
 </Card>:null;
}
