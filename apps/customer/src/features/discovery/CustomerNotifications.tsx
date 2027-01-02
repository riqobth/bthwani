import {OrderNotifications} from '@bthwani/ui/order-conversation';
import {ReservationNotifications} from '@bthwani/ui/reservation-notifications';
import {InquiryNotifications} from '@bthwani/ui/store-inquiry';
import {CustomerStoreOfferNotifications} from './CustomerStoreOfferNotifications';
import {useCallback,useEffect,useState} from 'react';
import {router} from 'expo-router';
import {AppState} from 'react-native';
import {Body,Button,SectionTitle,Stack} from '@bthwani/ui/components';
import {formatMoney,type OfferAlert,type OfferPriceAlert,type BasketReminderItem,type ProductClient,type Session} from '@bthwani/api-client';
import {CustomerNotificationPreferences} from './CustomerNotificationPreferences';
import {SupportNotifications} from '../support/SupportNotifications';
import {BasketReminderHistory} from '../notifications/BasketReminderHistory';

const notificationNavigationRevision=()=>0;

type Entry={kind:'availability';alert:OfferAlert}|{kind:'price';alert:OfferPriceAlert};
function key(entry:Entry){return `${entry.kind}:${entry.alert.itemId}`}
function summary(item:Entry){
 if(item.kind==='price'){
  const alert=item.alert;
  if(alert.notified&&alert.notifiedPriceMinor!==null){
   const unit=alert.measured?` لكل ١٠٠٠ ${alert.referenceUnit}`:` لكل ${alert.referenceUnit}`;
   return 'انخفض السعر إلى '+formatMoney(alert.notifiedPriceMinor,alert.referenceCurrency)+unit+
    (alert.read?' · تمت قراءة التنبيه':' · تنبيه جديد');
  }
  if(!alert.comparisonValid)return 'تغيّرت وحدة البيع أو العملة. أزل التنبيه وفعّله من جديد.';
  return 'تنبيه انخفاض السعر مفعّل';
 }
 return item.alert.notified?(item.alert.read?'تمت قراءة التنبيه':'عاد العرض للتوفر'):'تنبيه التوفر مفعّل';
}

export function CustomerNotifications({client,session,scope,onOrder,onMessage,onBasket}:{client:ProductClient;session:Session;scope:string;onOrder:(id:number)=>void;onMessage:(id:number)=>void;onBasket:(items:BasketReminderItem[],id:number)=>void}){
 const [snapshot,setSnapshot]=useState<{scope:string;items:Entry[]}|null>(null);
 const [attempt,setAttempt]=useState(0);
 const [failed,setFailed]=useState(false);
 const [writeFailed,setWriteFailed]=useState(false);
 const [pending,setPending]=useState<string|null>(null);
 const [supportDenied,setSupportDenied]=useState(false);
 const denySupport=useCallback(()=>setSupportDenied(true),[]);
 const items=snapshot?.scope===scope?snapshot.items:null;
 // biome-ignore lint/correctness/useExhaustiveDependencies: Polling and retry explicitly reload the inbox.
 useEffect(()=>{
  if(pending!==null)return;
  let live=true;setFailed(false);
  void Promise.all([client.offerAlerts(session),client.offerPriceAlerts(session)]).then(([availability,prices])=>{
   const entries:Entry[]=[...availability.map(alert=>({kind:'availability' as const,alert})),
    ...prices.map(alert=>({kind:'price' as const,alert}))];
   entries.sort((a,b)=>Number(b.alert.notified&&!b.alert.read)-Number(a.alert.notified&&!a.alert.read)||
    b.alert.itemId-a.alert.itemId||a.kind.localeCompare(b.kind));
   if(live)setSnapshot({scope,items:entries});
  },()=>{if(live)setFailed(true)});
  const timer=setInterval(()=>{if(AppState.currentState!=='background'&&AppState.currentState!=='inactive')setAttempt(n=>n+1)},15000);
  const subscription=AppState.addEventListener('change',state=>{if(state==='active')setAttempt(n=>n+1)});
  return ()=>{live=false;clearInterval(timer);subscription.remove()};
 },[client,session,scope,attempt,pending]);
 async function cancel(item:Entry){
  if(pending!==null)return;
  setPending(key(item));setWriteFailed(false);
  try{
   if(item.kind==='price')await client.setOfferPriceAlert(session,item.alert.itemId,false);
   else await client.setOfferAlert(session,item.alert.itemId,false);
   setSnapshot(v=>v?.scope===scope?{...v,items:v.items.filter(x=>key(x)!==key(item))}:v);
  }catch{setWriteFailed(true);setSnapshot(null);setAttempt(n=>n+1)}
  finally{setPending(null)}
 }
 async function open(item:Entry){
  if(pending!==null)return;
  setPending(key(item));setWriteFailed(false);
  try{
   const {itemId,notified,read}=item.alert;
   const current=item.kind==='price'?
    (notified&&!read?await client.readOfferPriceAlert(session,itemId):await client.offerPriceAlert(session,itemId)):
    (notified&&!read?await client.readOfferAlert(session,itemId):await client.offerAlert(session,itemId));
   if(current.withdrawn){setAttempt(n=>n+1);return}
   router.push({pathname:'/store/[id]',params:{id:String(current.storeId),
    ...(current.measured?{measuredItem:String(current.itemId)}:{item:String(current.itemId)}),from:'offer-alerts'}});
  }catch{setWriteFailed(true);setSnapshot(null);setAttempt(n=>n+1)}
  finally{setPending(null)}
 }
 function refresh(){setWriteFailed(false);setAttempt(n=>n+1)}
 return <Stack gap="md" width="100%" maxWidth={620} alignSelf="center" testID="customer-notification-center">
  <SectionTitle>الإشعارات والتنبيهات</SectionTitle>
  <SectionTitle>متابعة الطلبات</SectionTitle>
  <OrderNotifications client={client} session={session} onOpen={onOrder} onMessageOpen={onMessage} onAttentionOpen={onOrder}/>
  <ReservationNotifications client={client} session={session} onOpen={()=>router.push({pathname:'/',params:{reservations:'1',from:'notifications'}})}/>
  <InquiryNotifications client={client} session={session} onOpen={storeId=>router.push({
   pathname:'/store/[id]',params:{id:String(storeId),inquiry:'1',from:'notifications'}
  })}/>
  <SectionTitle>إشعارات الدعم</SectionTitle>
  {supportDenied?<><Body role="alert">لم يعد الوصول إلى إشعارات الدعم متاحًا.</Body>
   <Button variant="secondary" onPress={()=>setSupportDenied(false)}>إعادة التحقق من الوصول</Button></>:
   <SupportNotifications client={client} session={session} refresh={0} parentBusy={false}
    navigationRevision={notificationNavigationRevision} onScopeDenied={denySupport}
    onOpen={id=>{router.push({pathname:'/',params:{support:'1',supportCase:String(id),from:'notifications'}});return true}}/>}
  <SectionTitle>تذكيرات السلة</SectionTitle>
  <BasketReminderHistory client={client} session={session} embedded onOpen={onBasket}/>
  <CustomerStoreOfferNotifications client={client} session={session}/>
  <SectionTitle>تنبيهات المنتجات</SectionTitle>
  <Body color="muted">تابع عودة المنتجات للتوفر أو انخفاض أسعارها من تفاصيل العرض.</Body>
  {failed||writeFailed?<><Body role="alert" color="warning">تعذر تأكيد التحديث. أعد تحميل التنبيهات للتحقق.</Body>
   <Button variant="secondary" onPress={refresh}>إعادة تحميل التنبيهات</Button></>:null}
  {!items&&!failed?<Body role="status">جارٍ تحميل التنبيهات…</Body>:null}
  {items?.length===0?<Body role="status" color="muted">لا توجد تنبيهات منتجات بعد. يمكنك تفعيل التنبيه من تفاصيل المنتج.</Body>:null}
  {items?.map(item=><Stack key={key(item)} background="surface" borderWidth={1} borderColor="border" radius="card" padding="md" gap="sm">
   <Body emphasis="strong">{item.alert.title}</Body>
   {(!item.alert.withdrawn||item.alert.notified)?<Body color="muted">{summary(item)}</Body>:null}
   {item.alert.withdrawn?<Body color="muted">العرض لم يعد منشورًا</Body>:null}
   <Button variant="secondary" disabled={pending!==null||item.alert.withdrawn} onPress={()=>void open(item)}>فتح العرض</Button>
   <Button variant="ghost" disabled={pending!==null} onPress={()=>void cancel(item)}>{item.kind==='price'?'إزالة تنبيه السعر':'إزالة تنبيه التوفر'}</Button>
  </Stack>)}
  <Button variant="secondary" disabled={pending!==null} onPress={refresh}>تحديث التنبيهات</Button>
  <Button variant="ghost" onPress={()=>router.push({pathname:'/',params:{support:'1',from:'notifications'}})}>كل حالات الدعم</Button>
  <CustomerNotificationPreferences client={client} session={session}/>
 </Stack>;
}
