import {StoreShare} from '@bthwani/ui-expo/store-share';
import {ServiceError} from '@bthwani/api-client';
import {discountLabel} from './coupon-display';
import {useCallback,useEffect,useRef,useState} from 'react';
import Feather from '@expo/vector-icons/Feather';
import {formatMoney,type MarketingDays,type MarketingResults,type Session,type StoreCoupon,type StoreMarketingCampaign,type productClient} from '@bthwani/api-client';
import {Banner,Body,Button,Card,EmptyState,Field,SectionTitle,Stack} from '@bthwani/ui-expo/components';
import {StoreCampaignSurface,StoreCampaignTerms} from '@bthwani/ui-expo/store-sections';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {CouponsPanel} from './CouponsPanel';
import {couponDateAfter,couponDateInstant,couponScheduleLabel} from './coupon-schedule';

type Client=ReturnType<typeof productClient>;
type Props={client:Client;session:Session;storeId:number;storeName:string;active:boolean;disabled:boolean};
type Tab='coupons'|'campaigns'|'results'|'share';

export function MarketingWorkspace(props:Props){
 const [tab,setTab]=useState<Tab>('coupons');
 return <Stack gap="lg">
  <SectionTitle>التسويق</SectionTitle>
  <Stack flexDirection="row" flexWrap="wrap" gap="sm">
   {([['coupons','العروض والكوبونات'],['campaigns','الحملات'],['results','النتائج'],['share','مشاركة المتجر']] as const).map(([key,label])=>
    <Button key={key} compact selected={tab===key} variant={tab===key?'tonal':'ghost'} onPress={()=>setTab(key)}>{label}</Button>)}
  </Stack>
  {tab==='share'?(props.active?<PublishedLink {...props}/>:null):tab==='coupons'?<CouponsPanel {...props}/>:tab==='campaigns'?<Campaigns {...props}/>:<Results {...props}/>}
 </Stack>;
}

function Campaigns({client,session,storeId,storeName,active,disabled}:Props){
 const theme=useDesignTheme();
 const [rows,setRows]=useState<StoreMarketingCampaign[]|null>(null);
 const [coupons,setCoupons]=useState<StoreCoupon[]>([]);
 const [error,setError]=useState(''),[busy,setBusy]=useState(false),[form,setForm]=useState(false);
 const [selected,setSelected]=useState<number|null>(null),[title,setTitle]=useState('');
 const [start,setStart]=useState(''),[end,setEnd]=useState(''),[optIn,setOptIn]=useState(false),[review,setReview]=useState(false);
 const [change,setChange]=useState<{id:number;revision:number;enabled:boolean;platformOptIn:boolean;kind:'visibility'|'platform'}|null>(null);
 const generation=useRef(0),lock=useRef(false),live=useRef(active),pendingCreate=useRef<number|null>(null);
 live.current=active;
 const load=useCallback(async(message='')=>{
  const n=++generation.current;
  try{
   const [c,k]=await Promise.all([client.storeCampaigns(session,storeId),client.storeCoupons(session,storeId)]);
   if(n===generation.current&&live.current){
    setRows(c);setCoupons(k);
    const pending=pendingCreate.current;
    if(pending&&c.some(item=>item.couponId===pending)){
     setForm(false);setReview(false);setSelected(null);setTitle('');setOptIn(false);
     setError('وجدنا حملة مرتبطة بهذا الكوبون. راجع بياناتها قبل أي تعديل. لم نرسل طلب إنشاء آخر.');
    }else setError(message|| (pending?'تعذر تأكيد الإنشاء. راجع القائمة قبل المحاولة مجددًا.':''));
    pendingCreate.current=null;
    return c;
   }
  }catch{if(n===generation.current&&live.current){setRows(null);setError('تعذرت قراءة الحملات. أعد التحميل قبل التعديل.')}}
  return null;
 },[client,session,storeId]);
 useEffect(()=>{if(active)void load();return ()=>{generation.current++}},[active,load]);
 function resetForm(){setForm(false);setReview(false);setSelected(null);setTitle('');setOptIn(false)}
 async function mutate(action:()=>Promise<unknown>,createCouponId?:number){
  if(lock.current||disabled)return;
  lock.current=true;setBusy(true);setError('');
  try{await action();resetForm();await load()}
  catch{
   setReview(false);
   if(createCouponId)pendingCreate.current=createCouponId;
   await load('تعذر تأكيد التغيير. راجع الحالة المعروضة قبل المحاولة مجددًا.');
  }
  finally{setChange(null);lock.current=false;setBusy(false)}
 }
 const startAt=couponDateInstant(start),endsAt=couponDateInstant(end);
 const available=coupons.filter(c=>!rows?.some(r=>r.couponId===c.id));
 const selectedCoupon=available.find(c=>c.id===selected);
 const valid=!!selectedCoupon&&!!title.trim()&&!!startAt&&!!endsAt&&endsAt>startAt;
 function submit(){
  if(!selected||!startAt||!endsAt||!valid)return;
  void mutate(()=>client.createStoreCampaign(session,storeId,{
   couponId:selected,title:title.trim(),startsAt:startAt,endsAt,platformOptIn:optIn
  }),selected);
 }
 const [previewOpen,setPreviewOpen]=useState(false);
 return <Card gap="lg">
  <SectionTitle>حملات المتجر</SectionTitle>
  <Body color="muted">تحدد الحملة وقت ظهور الكوبون في المتجر. إيقافها لا يغيّر صلاحية الكوبون عند الدفع.</Body>
  {error?<Banner tone="warning" role="alert">{error}</Banner>:null}
  {rows===null?<Button variant="ghost" onPress={()=>void load()}>تحميل الحملات</Button>:<>
   <Button disabled={busy||disabled||!available.length} onPress={()=>{
    setStart(couponDateAfter(0)??'');setEnd(couponDateAfter(7)??'');setForm(true);setReview(false);setPreviewOpen(false);
   }}>إنشاء حملة</Button>
   {!available.length?<Body size="caption" color="muted">أنشئ كوبونًا غير مرتبط بحملة أولًا.</Body>:null}
   {form?<Stack gap="md">
    <SectionTitle>اختيار الكوبون</SectionTitle>
    {available.map(c=><Button key={c.id} selected={selected===c.id} variant={selected===c.id?'tonal':'ghost'} disabled={busy}
     onPress={()=>{setSelected(c.id);if(!title)setTitle(c.title);setReview(false)}}>{c.title} · {c.code}</Button>)}
    <Field label="عنوان الحملة" value={title} maxLength={80} onChangeText={v=>{setTitle(v);setReview(false)}} disabled={busy}/>
    <Field label="بداية العرض بتوقيت عدن" hint="سنة-شهر-يوم" value={start} onChangeText={v=>{setStart(v);setReview(false)}} disabled={busy}/>
    <Field label="نهاية العرض بتوقيت عدن" hint="يبدأ الإيقاف عند منتصف الليل في هذا اليوم" value={end} onChangeText={v=>{setEnd(v);setReview(false)}} disabled={busy}/>
    <Button variant={optIn?'tonal':'ghost'} selected={optIn} disabled={busy} onPress={()=>{setOptIn(!optIn);setReview(false)}}>
     {optIn?'مسموح عرضه في المنصة':'السماح بعرض الحملة في المنصة'}
    </Button>
    {review&&selectedCoupon?<Stack gap="sm">
     <Banner tone="info">معاينة بطاقة العميل عند ظهور الحملة. يعتمد الظهور على الموعد وحالة الكوبون وإذن المنصة.</Banner>
     <StoreCampaignSurface title={title.trim()} storeName={storeName}>
      <Button compact variant="tonal" expanded={previewOpen} onPress={()=>setPreviewOpen(v=>!v)}>
       {previewOpen?'إغلاق تفاصيل العرض':'تفاصيل العرض'}
      </Button>
      {previewOpen?<StoreCampaignTerms coupon={selectedCoupon}/>:null}
     </StoreCampaignSurface>
     <Body color="muted">بداية العرض {startAt?couponScheduleLabel(startAt):'غير محددة'}</Body>
     <Body color="muted">نهاية العرض {endsAt?couponScheduleLabel(endsAt):'غير محددة'}</Body>
     <Body color="muted">{optIn?'مسموح عرضها في المنصة':'للمتجر فقط'}</Body>
    </Stack>:null}
    {review?<Button disabled={!valid||busy||disabled} onPress={submit}>تأكيد إنشاء الحملة</Button>:
     <Button disabled={!valid||busy} onPress={()=>setReview(true)}>مراجعة الحملة</Button>}
    <Button variant="ghost" disabled={busy} onPress={()=>{setForm(false);setReview(false)}}>إلغاء</Button>
   </Stack>:null}
   {rows.length===0?<EmptyState icon={<Feather name="speaker" size={24} color={theme.accent}/>} title="لا توجد حملات بعد"/>:
    rows.map(c=>{const coupon=coupons.find(k=>k.id===c.couponId);return <Stack key={c.id} testID={`merchant-campaign-${c.id}`} gap="sm" padding="md" radius="control" borderWidth={1} borderColor="border">
     <Body emphasis="strong">{c.title}</Body>
     <Body color="muted">رمز الكوبون {coupon?.code??'غير متاح'}</Body>
     {coupon?<Stack gap="xs">
      <Body>تمويل الخصم من المتجر</Body>
      <Body color="muted">الخصم {discountLabel(coupon)}</Body>
      <Body color="muted">الحد الأدنى للسلة {coupon.currency?formatMoney(coupon.minSubtotalMinor,coupon.currency):`${coupon.minSubtotalMinor} وحدة نقدية صغرى`}</Body>
      <Body color="muted">{coupon.maxRedemptions==null?'عدد الاستخدامات غير محدود':`الاستخدامات المتبقية ${Math.max(0,coupon.maxRedemptions-coupon.redeemedCount)} من ${coupon.maxRedemptions}`}</Body>
      <Body color="muted">{coupon.active?'الكوبون مفعّل':'الكوبون معطّل'} · {coupon.startsAt?couponScheduleLabel(coupon.startsAt):'بلا بداية محددة'} · {coupon.expiresAt?couponScheduleLabel(coupon.expiresAt):'بلا نهاية محددة'}</Body>
      <Body size="caption" color="muted">تُراجع أهلية الكوبون عند الدفع.</Body>
     </Stack>:<Body color="muted">شروط الكوبون غير متاحة. حدّث الحملات للمراجعة.</Body>}
     <Body color="muted">بداية العرض {couponScheduleLabel(c.startsAt)}</Body>
     <Body color="muted">نهاية العرض {couponScheduleLabel(c.endsAt)}</Body>
     <Body color="muted">{!c.enabled?'متوقفة':Date.parse(c.endsAt)<=Date.now()?'انتهت':Date.parse(c.startsAt)>Date.now()?'مجدولة':'ضمن فترة العرض'} · {c.featured?'مميزة في المنصة':c.platformOptIn?'مسموح للمنصة':'للمتجر فقط'}</Body>
     <Button compact variant="ghost" disabled={busy||disabled} onPress={()=>setChange({id:c.id,revision:c.revision,enabled:!c.enabled,platformOptIn:c.platformOptIn,kind:'visibility'})}>
      {c.enabled?'إيقاف ظهور الحملة':'استئناف ظهور الحملة'}
     </Button>
     <Button compact variant="ghost" disabled={busy||disabled} onPress={()=>setChange({id:c.id,revision:c.revision,enabled:c.enabled,platformOptIn:!c.platformOptIn,kind:'platform'})}>
      {c.platformOptIn?'سحب إذن المنصة':'السماح للمنصة بالعرض'}
     </Button>
     {change?.id===c.id?<Stack gap="sm">
      <Banner tone="info">{change.kind==='visibility'?(change.enabled?'سيُستأنف ظهور الحملة وفق موعدها وإذن المنصة.':'إيقاف الظهور لا يوقف صلاحية الكوبون عند الدفع.'):(change.platformOptIn?'يسمح التغيير للمنصة باختيار الحملة للعرض.':'سيُسحب إذن عرض الحملة في المنصة.')}</Banner>
      <Button disabled={busy||disabled} onPress={()=>void mutate(()=>client.setStoreCampaign(session,storeId,change.id,{revision:change.revision,enabled:change.enabled,platformOptIn:change.platformOptIn}))}>
       {change.kind==='visibility'?'تأكيد تغيير الظهور':'تأكيد تغيير إذن المنصة'}
      </Button>
      <Button variant="ghost" disabled={busy} onPress={()=>setChange(null)}>إلغاء التغيير</Button>
     </Stack>:null}
    </Stack>})}
  </>}
  <Button compact variant="ghost" disabled={busy} onPress={()=>void load()}>تحديث الحملات</Button>
 </Card>;
}

function Results({client,session,storeId,active}:Props){
 const [days,setDays]=useState<MarketingDays>(7),[data,setData]=useState<MarketingResults|null>(null);
 const [names,setNames]=useState<StoreMarketingCampaign[]>([]),[error,setError]=useState(false),[revision,setRevision]=useState(0);
 useEffect(()=>{
  if(!active)return;
  void revision;
  let live=true;setData(null);setError(false);
  void Promise.all([client.storeMarketingResults(session,storeId,days),client.storeCampaigns(session,storeId)])
   .then(([r,c])=>{if(live){setData(r);setNames(c)}},()=>{if(live)setError(true)});
  return ()=>{live=false};
 },[client,session,storeId,days,active,revision]);
 return <Card gap="md">
  <SectionTitle>نتائج الكوبونات المرتبطة بالحملات</SectionTitle>
  <Body color="muted">طلبات مكتملة حسب تاريخ إنشائها. استخدام الكوبون لا يثبت أن الحملة سببت الطلب.</Body>
  <Stack flexDirection="row" gap="sm">
   {([7,30] as const).map(n=><Button key={n} compact selected={days===n} variant={days===n?'tonal':'ghost'} onPress={()=>setDays(n)}>آخر {n} يومًا</Button>)}
  </Stack>
  {error?<Banner tone="warning">تعذرت قراءة النتائج.</Banner>:!data?<Body role="status">جارٍ التحميل…</Body>:
   data.rows.length===0?<Body color="muted">لا توجد طلبات مكتملة مرتبطة في الفترة.</Body>:
   data.rows.map(r=><Stack key={r.campaignId+'-'+r.currency} gap="xs" padding="md" borderWidth={1} borderColor="border" radius="control">
    <Body emphasis="strong">{names.find(c=>c.id===r.campaignId)?.title??'حملة'}</Body>
    <Body>{r.completedOrders} طلب مكتمل</Body><Body>قيمة الطلبات {formatMoney(r.salesMinor,r.currency)}</Body>
    <Body color="muted">الخصم {formatMoney(r.discountMinor,r.currency)}</Body>
   </Stack>)}
  <Button variant="ghost" compact onPress={()=>setRevision(n=>n+1)}>تحديث النتائج</Button>
 </Card>;
}

function PublishedLink({client,storeId,storeName}:Props){
 const [state,setState]=useState<'loading'|'ready'|'unpublished'|'failed'>('loading');
 useEffect(()=>{
  if(state!=='loading')return;
  let live=true;
  void client.publicStore(storeId).then(()=>{
   if(live)setState('ready');
  },error=>{
   if(live)setState(error instanceof ServiceError&&error.status===404?'unpublished':'failed');
  });
  return ()=>{live=false};
 },[client,storeId,state]);
 return <Card gap="md">
  <SectionTitle>{storeName}</SectionTitle>
  {state==='ready'?<StoreShare merchant storeId={storeId}/>:<>
   <Body role="status">{state==='loading'?'جارٍ التحقق من رابط المتجر…':state==='unpublished'?'انشر المتجر أولًا لتتمكن من مشاركة رابطه.':'تعذر التحقق من رابط المتجر.'}</Body>
   {state!=='loading'?<Button onPress={()=>setState('loading')}>إعادة التحقق</Button>:null}
  </>}
 </Card>;
}
