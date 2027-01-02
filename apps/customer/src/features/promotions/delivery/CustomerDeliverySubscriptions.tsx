import {useCallback,useEffect,useRef,useState} from 'react';
import {Platform} from 'react-native';
import * as SecureStore from 'expo-secure-store';
import {uuid} from 'expo';
import {formatMoney,isNonNilUuid,ServiceError,type DeliveryStudyOffer,type DeliveryStudyStore,type DeliveryStudySubscription,type ProductClient,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,Card,SearchField,SectionTitle,Stack} from '@bthwani/ui/components';
import {router} from 'expo-router';
import {CustomerSyntheticPrizeWheel} from './CustomerSyntheticPrizeWheel';

type Command={kind:'start';requestId:string;plan:DeliveryStudyOffer}|{kind:'cancel';requestId:string;subscriptionId:string};
const native=Platform.OS!=='web';
const options={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
const environment=native?Array.from(JSON.stringify([process.env.EXPO_PUBLIC_API_URL,process.env.EXPO_PUBLIC_IDENTITY_URL]),
 c=>(c.codePointAt(0)??0).toString(16).padStart(6,'0')).join(''):'';
function checkpoint(scope:string){
 if(!/^[a-f0-9]{64}$/.test(scope))throw Error('Invalid account scope');
 const key=`bthwani.delivery-subscription.v1.${scope}.${environment}`;
 return {
  read():Command|undefined{
   const raw=native?SecureStore.getItem(key,options):globalThis.localStorage.getItem(key);
   if(!raw)return;
   const c=JSON.parse(raw) as Command;
   if(!isNonNilUuid(c.requestId)||(c.kind==='cancel'?!isNonNilUuid(c.subscriptionId):
    c.kind!=='start'||!c.plan||typeof c.plan.id!=='string'||!Number.isSafeInteger(c.plan.revision)))throw Error('Invalid checkpoint');
   return c;
  },
  write(c:Command){const raw=JSON.stringify(c);if(native)SecureStore.setItem(key,raw,options);else globalThis.localStorage.setItem(key,raw)},
  clear(){if(native)SecureStore.setItem(key,'',options);else globalThis.localStorage.removeItem(key)},
 };
}

function IncludedStores({plan,stores}:{plan:DeliveryStudyOffer;stores:DeliveryStudyStore[]}){
 const [open,setOpen]=useState(false),[query,setQuery]=useState('');
 const included=stores.filter(store=>plan.storeIds.includes(store.id));
 const normalize=(value:string)=>value.normalize('NFKD').replace(/[\u064B-\u065F\u0670]/g,'').toLowerCase().trim();
 const matches=included.filter(store=>normalize(store.name).includes(normalize(query)));
 return <Stack gap="xs">
  <Body color="muted">المتاجر المشمولة · {plan.storeIds.length}</Body>
  <Button compact variant="secondary" expanded={open} onPress={()=>{setOpen(!open);setQuery('')}}>
   {open?'إخفاء المتاجر':'عرض المتاجر المشمولة'}
  </Button>
  {open?<>
   {included.length>5?<SearchField accessibilityLabel="البحث في المتاجر المشمولة" placeholder="ابحث باسم المتجر"
    value={query} onChangeText={setQuery}/>:null}
   {matches.map(store=>{
    const id=Number(store.id);
    const canOpen=/^[1-9][0-9]*$/.test(store.id)&&Number.isSafeInteger(id);
    return canOpen?<Button key={store.id} compact variant="ghost"
     onPress={()=>router.push({pathname:'/store/[id]',params:{id:store.id}})}>{store.name}</Button>:
     <Body key={store.id}>{store.name}</Body>;
   })}
   {!matches.length?<Body color="muted">{query?'لا توجد متاجر مطابقة للبحث.':'تفاصيل المتاجر غير متاحة حاليًا.'}</Body>:null}
   {included.length<plan.storeIds.length?<Body color="muted">بعض تفاصيل المتاجر غير متاحة حاليًا.</Body>:null}
  </>:null}
 </Stack>;
}

export function CustomerDeliverySubscriptions({client,session,scope}:{client:ProductClient;session?:Session;scope?:string}){
 const [plans,setPlans]=useState<DeliveryStudyOffer[]|null>(null),[stores,setStores]=useState<DeliveryStudyStore[]>([]);
 const [sub,setSub]=useState<DeliveryStudySubscription|null>(null),[selected,setSelected]=useState<DeliveryStudyOffer|null>(null);
 const [consent,setConsent]=useState(false),[busy,setBusy]=useState(false),[error,setError]=useState('');
 const [pending,setPending]=useState<Command>();
 const lock=useRef(false);
 const load=useCallback(async()=>{
  if(!session)return;
  const [p,s,locations]=await Promise.all([client.deliveryStudyPlans(session),client.deliveryStudySubscription(session),client.deliveryStudyStores(session)]);
  setPlans(p);setSub(s);setStores(locations);
 },[client,session]);
 useEffect(()=>{
  if(!__DEV__||!session||!scope)return;
  let live=true;
  try{setPending(checkpoint(scope).read())}catch{setError('تعذر قراءة الطلب المحفوظ في الجهاز.')}
  void load().catch(()=>{if(live)setError('تعذر تحميل الباقات التجريبية. أعد المحاولة.')});
  return()=>{live=false};
 },[session,scope,load]);
 async function submit(cmd:Command){
  if(!session||!scope||lock.current)return;
  lock.current=true;setBusy(true);setError('');
  try{
   const store=checkpoint(scope);
   store.write(cmd);setPending(cmd);
   const saved=cmd.kind==='start'?await client.startDeliveryStudy(session,cmd.plan,cmd.requestId):
    await client.cancelDeliveryStudy(session,cmd.subscriptionId,cmd.requestId);
   store.clear();setPending(undefined);setSub(saved);setSelected(null);setConsent(false);
   void load().catch(()=>setError('تم حفظ الطلب. تعذر تحديث حالة الاشتراك الحالية.'));
  }catch(e){
   if(e instanceof ServiceError&&[400,409].includes(e.status)){
    checkpoint(scope).clear();setPending(undefined);
    setError('رُفض الطلب. حدّث الباقات وراجع الشروط الحالية.');
    void load().catch(()=>{});
   }else setError('لم تتأكد النتيجة. أعد إرسال الطلب المحفوظ لاستعادة حالته.');
  }finally{lock.current=false;setBusy(false)}
 }
 return <Stack gap="md" testID="customer-subscriptions"><Card>
  <SectionTitle>اشتراك التوصيل</SectionTitle>
  {!__DEV__?<Banner tone="info" role="status">لا توجد باقات توصيل متاحة للاشتراك حاليًا.</Banner>:
   !session||!scope?<Banner tone="info" role="status">سجّل الدخول لعرض الباقات التجريبية.</Banner>:<>
    <Banner tone="info" role="status">باقات محلية افتراضية. لا تُخصم أموال حقيقية ولا تتجدد الباقة تلقائيًا. ربط رسوم الطلب يخضع للتحقق المتكامل.</Banner>
    {error?<Banner tone="warning" role="alert">{error}</Banner>:null}
    {pending?<Button disabled={busy} onPress={()=>void submit(pending)}>إعادة إرسال الطلب المحفوظ</Button>:null}
    <Button variant="ghost" disabled={busy} onPress={()=>void load().catch(()=>setError('تعذر تحديث الباقات.'))}>تحديث الباقات</Button>
    {sub?<Stack gap="sm">
     <SectionTitle>اشتراكك التجريبي</SectionTitle>
     <Body emphasis="strong">{sub.plan.name}</Body>
     <Body>{sub.cancelled?'الإلغاء مجدول حتى نهاية المدة':'نشط حتى'} · {new Date(sub.ends).toLocaleDateString('ar')}</Body>
     <Body color="muted">ينتهي دون تجديد أو دفع.</Body>
     {!sub.cancelled?<Button variant="secondary" disabled={busy||!!pending}
      onPress={()=>void submit({kind:'cancel',requestId:uuid.v4(),subscriptionId:sub.id})}>جدولة إلغاء الاشتراك التجريبي</Button>:null}
    </Stack>:null}
    <CustomerSyntheticPrizeWheel key={scope} client={client} session={session}/>
    {plans===null&&!error?<Body color="muted">جارٍ تحميل الباقات…</Body>:null}
    {plans?.length===0?<Body color="muted">لا توجد باقات تجريبية منشورة حاليًا.</Body>:null}
    {plans?.map(p=><Stack key={p.id} gap="sm" padding="md" radius="control" borderWidth={1} borderColor="border">
     <SectionTitle>{p.name}</SectionTitle>
     <Body>{formatMoney(p.price,p.currency)} تجريبي · {p.days} يومًا</Body>
     <Body color="muted">{p.deliveries} توصيلات مشمولة · حد الطلب {formatMoney(p.minimum,p.currency)}</Body>
     <IncludedStores plan={p} stores={stores}/>
     {!sub?<Button disabled={busy||!!pending} onPress={()=>{setSelected(p);setConsent(false)}}>مراجعة {p.name}</Button>:null}
    </Stack>)}
    {selected&&!sub?<Stack gap="sm">
     <SectionTitle>مراجعة شروط {selected.name}</SectionTitle>
     <Body>{formatMoney(selected.price,selected.currency)} تجريبي مقابل {selected.deliveries} توصيلات خلال {selected.days} يومًا، وحد الطلب {formatMoney(selected.minimum,selected.currency)}. لا تجديد تلقائي.</Body>
     <Button variant={consent?'tonal':'secondary'} selected={consent} onPress={()=>setConsent(v=>!v)}>{consent?'تمت الموافقة على الشروط':'أوافق على شروط التجربة'}</Button>
     <Button disabled={!consent||busy||!!pending} onPress={()=>void submit({kind:'start',requestId:uuid.v4(),plan:selected})}>تأكيد الاشتراك التجريبي</Button>
     <Button variant="ghost" onPress={()=>{setSelected(null);setConsent(false)}}>رجوع</Button>
    </Stack>:null}
   </>}
  <Button variant="secondary" onPress={()=>router.replace({pathname:'/',params:{browse:'1'}})}>تصفح المتاجر</Button>
 </Card></Stack>;
}
