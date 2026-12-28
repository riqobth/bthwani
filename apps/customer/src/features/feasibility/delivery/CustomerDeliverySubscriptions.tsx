import {useCallback,useEffect,useState} from 'react';
import {ServiceError} from '@bthwani/api-client';
import type {DeliveryStudyOffer,DeliveryStudyStore,DeliveryStudySubscription,ProductClient,Session} from '@bthwani/api-client';
import {Banner,Body,Button,Card,SectionTitle,Stack} from '@bthwani/ui/components';
import {router} from 'expo-router';

export function CustomerDeliverySubscriptions({client,session}:{client:ProductClient;session?:Session}){
 const [plans,setPlans]=useState<DeliveryStudyOffer[]|null>(null);
 const [stores,setStores]=useState<DeliveryStudyStore[]>([]);
 const [sub,setSub]=useState<DeliveryStudySubscription|null>(null);
 const [selected,setSelected]=useState<DeliveryStudyOffer|null>(null);
 const [consent,setConsent]=useState(false),[busy,setBusy]=useState(false),[error,setError]=useState('');
 const [feePreview,setFeePreview]=useState<{covered:boolean;netFeeMinor:number;discountMinor:number;remainingDeliveries:number;reason:string|null;consumed?:boolean}|null>(null);
 const [trialOrderSeq,setTrialOrderSeq]=useState(1);
 const [wheelResult,setWheelResult]=useState<{prizeUnits:number;remainingBudgetUnits:number}|null>(null);
 const [wheelNote,setWheelNote]=useState('');
 const load=useCallback(async()=>{
  if(!session)return;
  const [p,s,locations]=await Promise.all([client.deliveryStudyPlans(session),client.deliveryStudySubscription(session),client.deliveryStudyStores(session)]);
  setPlans(p);setSub(s);setStores(locations);
 },[client,session]);
 useEffect(()=>{
  if(!__DEV__||!session)return;
  let current=true;
  void load().catch(()=>{if(current)setError('تعذر تحميل الباقات التجريبية. أعد المحاولة.');});
  return ()=>{current=false};
 },[session,load]);
 async function change(action:()=>Promise<unknown>){
  if(busy)return;
  setBusy(true);setError('');
  try{await action();setSelected(null);setConsent(false);await load();}
  catch(e){setError(e instanceof ServiceError&&e.status===409?
   'تغيرت شروط الباقة أو يوجد اشتراك نشط. حدّث البيانات قبل المحاولة.':'تعذر تأكيد العملية. حدّث البيانات قبل المحاولة.');}
  finally{setBusy(false)}
 }
 return <Stack gap="md" testID="customer-subscriptions">
  <Card>
   <SectionTitle>اشتراك التوصيل</SectionTitle>
   {!__DEV__?<Banner tone="info" role="status">لا توجد باقات توصيل متاحة للاشتراك حاليًا.</Banner>:
    !session?<Banner tone="info" role="status">سجّل الدخول لعرض الباقات التجريبية.</Banner>:<>
     <Banner tone="info" role="status">باقات محلية افتراضية للتطوير الحي (1200 / 1800 / 3000 وحدة مقابل 4 / 6 / 12 توصيلات). لا تُخصم أموال ولا تتغير رسوم الطلبات الفعلية.</Banner>
     {error?<Banner tone="warning" role="alert">{error}</Banner>:null}
     <Button variant="ghost" disabled={busy} onPress={()=>void change(load)}>تحديث الباقات</Button>
     {sub?<Stack gap="sm">
      <SectionTitle>اشتراكك التجريبي</SectionTitle>
      <Body emphasis="strong">{sub.plan.name}</Body>
      <Body>{sub.cancelled?'الإلغاء مجدول حتى نهاية المدة':'نشط حتى'} · {new Date(sub.ends).toLocaleDateString('ar')}</Body>
      <Body color="muted">ينتهي تلقائيًا دون تجديد أو دفع.</Body>
      {!sub.cancelled?<Button variant="secondary" disabled={busy} onPress={()=>void change(()=>client.cancelDeliveryStudy(session))}>جدولة إلغاء الاشتراك التجريبي</Button>:null}
      <Button variant="tonal" disabled={busy} onPress={()=>{
       const storeId=sub.plan.storeIds[0];
       if(!storeId)return;
       setBusy(true);setError('');
       void client.previewDeliveryStudyOrderFee(session,{storeId,subtotalMinor:Math.max(sub.plan.minimum,3000),baseDeliveryFeeMinor:400,consume:false})
        .then(res=>setFeePreview({...res,consumed:false}))
        .catch(()=>setError('تعذر محاكاة رسوم التوصيل التجريبية.'))
        .finally(()=>setBusy(false));
      }}>معاينة أثر الاشتراك على رسوم طلب تجريبي</Button>
      <Button variant="secondary" disabled={busy} onPress={()=>{
       const storeId=sub.plan.storeIds[0];
       if(!storeId)return;
       const seq=trialOrderSeq;
       setTrialOrderSeq(n=>n+1);
       setBusy(true);setError('');
       void client.previewDeliveryStudyOrderFee(session,{orderId:`trial-${seq}`,storeId,subtotalMinor:Math.max(sub.plan.minimum,3000),baseDeliveryFeeMinor:400,consume:true})
        .then(res=>setFeePreview({...res,consumed:true}))
        .catch(()=>setError('تعذر تجربة استهلاك التوصيلة.'))
        .finally(()=>setBusy(false));
      }}>تجربة استهلاك توصيلة من الباقة</Button>
      {feePreview?<Banner tone={feePreview.covered?'info':'warning'} role="status">
       {feePreview.covered
        ?`${feePreview.consumed?'تم استهلاك توصيلة تجريبية':'معاينة فقط'}: خُصم ${feePreview.discountMinor} وحدة · الصافي ${feePreview.netFeeMinor} · المتبقي ${feePreview.remainingDeliveries} توصيلات (بيانات افتراضية).`
        :(feePreview.reason??'غير مشمول في التجربة.')}
      </Banner>:null}
     </Stack>:null}
     <Stack gap="sm" padding="md" radius="control" borderWidth={1} borderColor="border">
      <SectionTitle>عجلة الجوائز التجريبية</SectionTitle>
      <Body color="muted">إعدادات التطوير المحلي الافتراضية: ميزانية 3000 وحدة · الجوائز (0 / 100 / 300 وحدة) · سحب واحد مجاني لكل مستخدم دون أي أثر مالي حقيقي.</Body>
      <Button variant="secondary" disabled={busy||wheelResult!==null} onPress={()=>{
       setBusy(true);setWheelNote('');
       void client.spinDeliveryStudyWheel(session)
        .then(res=>setWheelResult(res))
        .catch(e=>setWheelNote(e instanceof ServiceError&&e.status===409?'تمت المشاركة مسبقًا أو انتهت ميزانية التجربة.':'تعذر إجراء السحب التجريبي.'))
        .finally(()=>setBusy(false));
      }}>تدوير عجلة الجوائز التجريبية</Button>
      {wheelResult?<Banner tone="info" role="status">{`النتيجة التجريبية: ${wheelResult.prizeUnits} وحدة · المتبقي من الميزانية الافتراضية ${wheelResult.remainingBudgetUnits}`}</Banner>:null}
      {wheelNote?<Banner tone="warning" role="alert">{wheelNote}</Banner>:null}
     </Stack>
     {plans===null&&!error?<Body color="muted">جارٍ تحميل الباقات…</Body>:null}
     {plans?.length===0?<Body color="muted">لا توجد باقات تجريبية منشورة حاليًا.</Body>:null}
     {plans?.map(p=><Stack key={p.id} gap="sm" padding="md" radius="control" borderWidth={1} borderColor="border">
      <SectionTitle>{p.name}</SectionTitle>
      <Body>{p.price} وحدة تجريبية · {p.days} يومًا</Body>
      <Body color="muted">{p.deliveries} توصيلات مشمولة · حد الطلب {p.minimum} وحدة</Body>
      <Body color="muted">المتاجر المشمولة {stores.filter(store=>p.storeIds.includes(store.id)).map(store=>store.name).join('، ')}</Body>
      {!sub?<Button disabled={busy} onPress={()=>{setSelected(p);setConsent(false)}}>مراجعة {p.name}</Button>:null}
     </Stack>)}
     {selected&&!sub?<Stack gap="sm">
      <SectionTitle>مراجعة شروط {selected.name}</SectionTitle>
      <Body>{selected.price} وحدة تجريبية مقابل {selected.deliveries} توصيلات خلال {selected.days} يومًا، وحد الطلب {selected.minimum} وحدة. لا تجديد تلقائي.</Body>
      <Button variant={consent?'tonal':'secondary'} selected={consent} onPress={()=>setConsent(v=>!v)}>{consent?'تمت الموافقة على الشروط':'أوافق على شروط التجربة'}</Button>
      <Button disabled={!consent||busy} onPress={()=>void change(()=>client.startDeliveryStudy(session,selected))}>تأكيد الاشتراك التجريبي</Button>
      <Button variant="ghost" onPress={()=>{setSelected(null);setConsent(false)}}>رجوع</Button>
     </Stack>:null}
    </>}
   <Button variant="secondary" onPress={()=>router.replace({pathname:'/',params:{browse:'1'}})}>تصفح المتاجر</Button>
  </Card>
 </Stack>;
}
