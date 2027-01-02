import {ScrollView} from 'react-native';
import {spacing} from '@bthwani/design-system';
import {StoreShare} from '@bthwani/ui/store-share';
import {ServiceError} from '@bthwani/api-client';
import {couponLimitLabel,discountLabel} from './coupon-display';
import {useCallback,useEffect,useRef,useState} from 'react';
import Feather from '@expo/vector-icons/Feather';
import {formatMoney,type MarketingDays,type MarketingResults,type Session,type StoreStockPriorities,type StoreCoupon,type StoreMarketingCampaign,type productClient} from '@bthwani/api-client';
import {Banner,Body,Button,Card,EmptyState,Field,SectionTitle,Stack} from '@bthwani/ui/components';
import {StoreCampaignSurface,StoreCampaignTerms} from '@bthwani/ui/store-sections';
import {useDesignTheme} from '@bthwani/ui/theme';
import {MerchantLoyaltyProgram} from './MerchantLoyaltyProgram';
import {StorePlatformOffers} from './StorePlatformOffers';
import {CouponsPanel} from './CouponsPanel';
import {MerchantDeliveryStudyPlans} from './delivery/DeliveryStudyPlans';
import {couponScheduleState,couponDateAfter,couponDateInstant,couponScheduleLabel} from './coupon-schedule';

type Client=ReturnType<typeof productClient>;
type Props={client:Client;session:Session;storeId:number;storeName:string;active:boolean;disabled:boolean;onOpenStock?:(itemId:number)=>void;onOpenOrders?:()=>void};
type Tab='coupons'|'campaigns'|'delivery'|'results'|'share'|'loyalty'|'platform';

export function MarketingWorkspace(props:Props){
 const [tab,setTab]=useState<Tab>('coupons');
 return <Stack gap="lg">
  <SectionTitle>التسويق</SectionTitle>
  <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{gap:spacing.xs,paddingVertical:spacing.xxs}}>
   {([['coupons','العروض والكوبونات'],['campaigns','الحملات'],['delivery','اشتراكات التوصيل'],['loyalty','الولاء'],['platform','تمويل المنصة'],['results','النتائج'],['share','مشاركة المتجر']] as const).map(([key,label])=>
    <Button key={key} compact selected={tab===key} variant={tab===key?'tonal':'secondary'} onPress={()=>setTab(key)}>{label}</Button>)}
  </ScrollView>
  {tab==='platform'?<StorePlatformOffers client={props.client} session={props.session} storeId={props.storeId} disabled={props.disabled}/>:tab==='share'?(props.active?<PublishedLink {...props}/>:null):tab==='coupons'?<CouponsPanel {...props}/>:tab==='campaigns'?<Campaigns {...props}/>:tab==='loyalty'?<MerchantLoyaltyProgram client={props.client} session={props.session} storeId={props.storeId} disabled={props.disabled}/>:tab==='delivery'?<MerchantDeliveryStudyPlans client={props.client} session={props.session} storeId={props.storeId}/>:<Results {...props}/>}
 </Stack>;
}

function Campaigns({client,session,storeId,storeName,active,disabled}:Props){
 const theme=useDesignTheme();
 const [rows,setRows]=useState<StoreMarketingCampaign[]|null>(null);
 const [coupons,setCoupons]=useState<StoreCoupon[]>([]);
 const [couponsError,setCouponsError]=useState(false);
 const [error,setError]=useState(''),[busy,setBusy]=useState(false),[form,setForm]=useState(false);
 const [selected,setSelected]=useState<number|null>(null),[title,setTitle]=useState('');
 const [start,setStart]=useState(''),[end,setEnd]=useState(''),[optIn,setOptIn]=useState(false),[budgetCap,setBudgetCap]=useState(''),[review,setReview]=useState(false);
 const [change,setChange]=useState<{id:number;revision:number;enabled:boolean;platformOptIn:boolean;kind:'visibility'|'platform'}|null>(null);
 const generation=useRef(0),lock=useRef(false),live=useRef(active),pendingCreate=useRef<number|null>(null);
 live.current=active;
 const load=useCallback(async(message='')=>{
  const n=++generation.current;
  const [campaignsResult,couponsResult]=await Promise.allSettled([
   client.storeCampaigns(session,storeId),
   client.storeCoupons(session,storeId),
  ]);
  if(n!==generation.current||!live.current)return null;
  if(couponsResult.status==='fulfilled'){
   setCoupons(couponsResult.value);
   setCouponsError(false);
  }else{
   setCoupons([]);
   setCouponsError(true);
  }
  if(campaignsResult.status==='fulfilled'){
   const c=campaignsResult.value;
   setRows(c);
   const pending=pendingCreate.current;
   if(pending&&c.some(item=>item.couponId===pending)){
    setForm(false);setReview(false);setSelected(null);setTitle('');setOptIn(false);
    setError('وجدنا حملة مرتبطة بهذا الكوبون. راجع بياناتها قبل أي تعديل. لم نرسل طلب إنشاء آخر.');
   }else{
    setError(message||(pending?'تعذر تأكيد الإنشاء. راجع القائمة قبل المحاولة مجددًا.':''));
   }
   pendingCreate.current=null;
   return c;
  }
  setRows(null);
  setError('تعذرت قراءة الحملات. أعد التحميل قبل التعديل.');
  return null;
 },[client,session,storeId]);
 useEffect(()=>{if(active)void load();return ()=>{generation.current++}},[active,load]);
 function resetForm(){setForm(false);setReview(false);setSelected(null);setTitle('');setOptIn(false);setBudgetCap('')}
 async function mutate(action:()=>Promise<unknown>,createCouponId?:number){
  if(lock.current||disabled)return;
  lock.current=true;setBusy(true);setError('');
  try{await action();resetForm();await load()}
  catch(error){
   setReview(false);
   if(createCouponId&&error instanceof ServiceError&&error.status===400){
    await load('تعذّر إنشاء الحملة. راجع العنوان وفترة العرض وحالة الكوبون وحدّ الاستخدام.');
    return;
   }
   if(createCouponId)pendingCreate.current=createCouponId;
   await load('تعذر تأكيد التغيير. راجع الحالة المعروضة قبل المحاولة مجددًا.');
  }
  finally{setChange(null);lock.current=false;setBusy(false)}
 }
 const startAt=couponDateInstant(start),endsAt=couponDateInstant(end);
 const linked=new Set(rows?.map(r=>r.couponId));
 const available=coupons.filter(c=>c.fundingSource==='merchant'&&!c.customerBound&&!linked.has(c.id)&&c.active&&
  couponScheduleState(c)!=='expired'&&(c.maxRedemptions==null||c.redeemedCount<c.maxRedemptions));
 const selectedCoupon=available.find(c=>c.id===selected);
 const windowStart=selectedCoupon?.startsAt&&startAt&&Date.parse(selectedCoupon.startsAt)>Date.parse(startAt)?selectedCoupon.startsAt:startAt;
 const windowEnd=selectedCoupon?.expiresAt&&endsAt&&Date.parse(selectedCoupon.expiresAt)<Date.parse(endsAt)?selectedCoupon.expiresAt:endsAt;
 const usable=!!windowStart&&!!windowEnd&&Date.parse(windowEnd)>Math.max(Date.now(),Date.parse(windowStart));
 const parsedBudget=budgetCap.trim()===''?null:/^[1-9][0-9]*$/.test(budgetCap.trim())&&Number.isSafeInteger(Number(budgetCap.trim()))?Number(budgetCap.trim()):'invalid';
 const budgetCurrency=selectedCoupon?.currency??'YER';
 const valid=!!selectedCoupon&&!!title.trim()&&usable&&parsedBudget!=='invalid';
 function submit(){
  if(!selected||!startAt||!endsAt||!valid||!windowEnd||Date.parse(windowEnd)<=Date.now()){setReview(false);setError('راجع فترة العرض وصلاحية الكوبون والميزانية.');return}
  void mutate(()=>client.createStoreCampaign(session,storeId,{
   couponId:selected,title:title.trim(),startsAt:startAt,endsAt,platformOptIn:optIn,
   ...(parsedBudget!==null?{budgetCapMinor:parsedBudget,budgetCurrency}:{}),
  }),selected);
 }
 const [previewOpen,setPreviewOpen]=useState(false);
 return <Card gap="lg">
  <SectionTitle>حملات المتجر</SectionTitle>
  <Body color="muted">تحدد الحملة وقت ظهور الكوبون في المتجر. إيقافها لا يغيّر صلاحية الكوبون عند الدفع.</Body>
  {error?<Banner tone="warning" role="alert">{error}</Banner>:null}
  {couponsError?<Banner tone="warning" role="status">تعذّرت قراءة شروط الكوبونات حاليًا. يمكنك مراجعة الحملات الحالية، لكن إنشاء حملة جديدة متوقف حتى تنجح القراءة.</Banner>:null}
  {rows===null?<Button variant="secondary" onPress={()=>void load()}>تحميل الحملات</Button>:<>
   <Button disabled={busy||disabled||couponsError||!available.length} onPress={()=>{
    setStart(couponDateAfter(0)??'');setEnd(couponDateAfter(7)??'');setForm(true);setReview(false);setPreviewOpen(false);
   }}>إنشاء حملة</Button>
   {!couponsError&&!available.length?<Body size="caption" color="muted">اختر كوبونًا مفعّلًا لم تنتهِ صلاحيته أو استخداماته وغير مرتبط بحملة.</Body>:null}
   {!couponsError&&!form&&available.length?<Body color="muted">فرصة للنمو · لديك {available.length} من الكوبونات المتاحة بلا حملة. راجع حدودها قبل عرضها.</Body>:null}
   {form?<Stack gap="md">
    <SectionTitle>اختيار الكوبون</SectionTitle>
    {available.map(c=><Button key={c.id} compact selected={selected===c.id} variant={selected===c.id?'tonal':'secondary'} disabled={busy}
     onPress={()=>{setSelected(c.id);if(!title||title===selectedCoupon?.title)setTitle(c.title);setReview(false)}}>{c.title} · {c.code}</Button>)}
    <Field label="عنوان الحملة" value={title} maxLength={80} onChangeText={v=>{setTitle(v);setReview(false)}} disabled={busy}/>
    <Field label="بداية العرض بتوقيت عدن" hint="سنة-شهر-يوم" value={start} onChangeText={v=>{setStart(v);setReview(false)}} disabled={busy}/>
    <Field label="نهاية العرض بتوقيت عدن" hint="يبدأ الإيقاف عند منتصف الليل في هذا اليوم" value={end} onChangeText={v=>{setEnd(v);setReview(false)}} disabled={busy}/>
    <Field label={`سقف الميزانية الكلي بالوحدة الصغرى (${budgetCurrency}) — اختياري`} hint="تتوقف الحملة تلقائيًا عند استنفاد الميزانية" keyboardType="numeric" value={budgetCap} onChangeText={v=>{setBudgetCap(v);setReview(false)}} disabled={busy}/>
    <Button compact variant={optIn?'tonal':'secondary'} selected={optIn} disabled={busy} onPress={()=>{setOptIn(!optIn);setReview(false)}}>
     {optIn?'مسموح عرضه في المنصة':'السماح بعرض الحملة في المنصة'}
    </Button>
    {selectedCoupon&&startAt&&endsAt&&!usable?<Banner tone="warning">اختر فترة قادمة أو جارية تتداخل مع صلاحية الكوبون.</Banner>:null}
    {review&&selectedCoupon?<Stack gap="sm">
     <Banner tone="info">معاينة بطاقة العميل عند ظهور الحملة. يعتمد الظهور على الموعد وحالة الكوبون وإذن المنصة.</Banner>
     <StoreCampaignSurface title={title.trim()} storeName={storeName}>
      <Button compact variant="tonal" expanded={previewOpen} onPress={()=>setPreviewOpen(v=>!v)}>
       {previewOpen?'إغلاق تفاصيل العرض':'تفاصيل العرض'}
      </Button>
      {previewOpen?<StoreCampaignTerms coupon={selectedCoupon}/>:null}
     </StoreCampaignSurface>
     <Body>يتحمل المتجر الخصم ({discountLabel(selectedCoupon)}) · {selectedCoupon.maxRedemptions==null?'الاستخدام غير محدود':`المتبقي ${selectedCoupon.maxRedemptions-selectedCoupon.redeemedCount} استخدام`}</Body>
     <Body color="muted">{couponLimitLabel(selectedCoupon.discountValue,selectedCoupon.discountType==='fixed_minor'?selectedCoupon.currency:null,selectedCoupon.maxRedemptions,selectedCoupon.redeemedCount)}</Body>
     {windowStart&&windowEnd?<Body color="muted">فترة الظهور الممكنة بتوقيت عدن من {couponScheduleLabel(windowStart)} إلى {couponScheduleLabel(windowEnd)}</Body>:null}
     <Body color="muted">{optIn?'مسموح عرضها في المنصة':'للمتجر فقط'}</Body>
    </Stack>:null}
    {review?<Button disabled={!valid||busy||disabled} onPress={submit}>تأكيد إنشاء الحملة</Button>:
     <Button disabled={!valid||busy} onPress={()=>setReview(true)}>مراجعة الحملة</Button>}
    <Button compact variant="secondary" disabled={busy} onPress={()=>{setForm(false);setReview(false)}}>إلغاء</Button>
   </Stack>:null}
   {rows.length===0?<EmptyState icon={<Feather name="speaker" size={24} color={theme.accent}/>} title="لا توجد حملات بعد"/>:
    rows.map(c=>{const coupon=coupons.find(k=>k.id===c.couponId);return <Stack key={c.id} testID={`merchant-campaign-${c.id}`} gap="sm" padding="md" radius="control" borderWidth={1} borderColor="border">
     <Body emphasis="strong">{c.title}</Body>
     <Body color="muted">رمز الكوبون {coupon?.code??'غير متاح'}</Body>
     {coupon?<Stack gap="xs">
      <Body>{coupon.fundingSource==='platform'?'تمويل الخصم من المنصة':'تمويل الخصم من المتجر'}</Body>
      <Body color="muted">الخصم {discountLabel(coupon)}</Body>
      <Body color="muted">الحد الأدنى للسلة {coupon.currency?formatMoney(coupon.minSubtotalMinor,coupon.currency):`${coupon.minSubtotalMinor} وحدة نقدية صغرى`}</Body>
      <Body color="muted">{coupon.maxRedemptions==null?'عدد الاستخدامات غير محدود':`الاستخدامات المتبقية ${Math.max(0,coupon.maxRedemptions-coupon.redeemedCount)} من ${coupon.maxRedemptions}`}</Body>
      <Body color="muted">{coupon.active?'الكوبون مفعّل':'الكوبون معطّل'} · {coupon.startsAt?couponScheduleLabel(coupon.startsAt):'بلا بداية محددة'} · {coupon.expiresAt?couponScheduleLabel(coupon.expiresAt):'بلا نهاية محددة'}</Body>
      <Body size="caption" color="muted">تُراجع أهلية الكوبون عند الدفع.</Body>
     </Stack>:<Body color="muted">شروط الكوبون غير متاحة. حدّث الحملات للمراجعة.</Body>}
     <Body color="muted">بداية العرض {couponScheduleLabel(c.startsAt)}</Body>
     <Body color="muted">نهاية العرض {couponScheduleLabel(c.endsAt)}</Body>
     {c.budgetCapMinor!=null&&c.budgetCurrency?<Body color="muted">الميزانية المصروفة {formatMoney(c.spentMinor,c.budgetCurrency)} من {formatMoney(c.budgetCapMinor,c.budgetCurrency)}</Body>:null}
     {c.budgetExhaustedAt?<Banner tone="warning" role="status">متوقفة تلقائيًا لاستنفاد الميزانية في {couponScheduleLabel(c.budgetExhaustedAt)}</Banner>:null}
     <Body color="muted">{!c.enabled?(c.budgetExhaustedAt?'متوقفة لاستنفاد الميزانية':'متوقفة'):Date.parse(c.endsAt)<=Date.now()?'انتهت':Date.parse(c.startsAt)>Date.now()?'مجدولة':'ضمن فترة العرض'} · {c.featured?'مميزة في المنصة':c.platformOptIn?'مسموح للمنصة':'للمتجر فقط'}</Body>
     {c.enabled&&Date.parse(c.startsAt)<=Date.now()&&Date.now()<Date.parse(c.endsAt)?
      <CampaignShare key={c.id+':'+c.revision} client={client} storeId={storeId} campaignId={c.id}/>:null}
     {coupon?.fundingSource!=='platform'?<><Button compact variant="secondary" disabled={busy||disabled||(!c.enabled&&c.budgetCapMinor!=null&&c.spentMinor>=c.budgetCapMinor)} onPress={()=>setChange({id:c.id,revision:c.revision,enabled:!c.enabled,platformOptIn:c.platformOptIn,kind:'visibility'})}>
      {c.enabled?'إيقاف ظهور الحملة':'استئناف ظهور الحملة'}
     </Button>
     <Button compact variant="secondary" disabled={busy||disabled} onPress={()=>setChange({id:c.id,revision:c.revision,enabled:c.enabled,platformOptIn:!c.platformOptIn,kind:'platform'})}>
      {c.platformOptIn?'سحب إذن المنصة':'السماح للمنصة بالعرض'}
     </Button>
     {change?.id===c.id?<Stack gap="sm">
      <Banner tone="info">{change.kind==='visibility'?(change.enabled?'سيُستأنف ظهور الحملة وفق موعدها وإذن المنصة.':'إيقاف الظهور لا يوقف صلاحية الكوبون عند الدفع.'):(change.platformOptIn?'يسمح التغيير للمنصة باختيار الحملة للعرض.':'سيُسحب إذن عرض الحملة في المنصة.')}</Banner>
      <Button disabled={busy||disabled} onPress={()=>void mutate(()=>client.setStoreCampaign(session,storeId,change.id,{revision:change.revision,enabled:change.enabled,platformOptIn:change.platformOptIn}))}>
       {change.kind==='visibility'?'تأكيد تغيير الظهور':'تأكيد تغيير إذن المنصة'}
      </Button>
      <Button compact variant="secondary" disabled={busy} onPress={()=>setChange(null)}>إلغاء التغيير</Button>
     </Stack>:null}</>:null}
    </Stack>})}
  </>}
  <Button compact variant="secondary" disabled={busy} onPress={()=>void load()}>تحديث الحملات</Button>
 </Card>;
}

function CampaignShare({client,storeId,campaignId}:{client:Client;storeId:number;campaignId:number}){
 const [state,setState]=useState<'closed'|'loading'|'ready'|'unavailable'|'failed'>('closed');
 useEffect(()=>{
  if(state!=='loading')return;
  let live=true;
  void client.publicCampaignDetail(storeId,campaignId,false).then(
   ()=>{if(live)setState('ready')},
   error=>{if(live)setState(error instanceof ServiceError&&error.status===404?'unavailable':'failed')});
  return ()=>{live=false};
 },[client,storeId,campaignId,state]);
 return <Stack gap="xs">
  {state==='ready'?<>
   <Body color="muted">شارك رابط الحملة مع العميل. يمكنه اختيار ربط طلبه بها عند الدفع.</Body>
   <StoreShare merchant storeId={storeId} campaignId={campaignId}/>
   <Button compact variant="secondary" onPress={()=>setState('closed')}>إخفاء الرابط</Button>
  </>:<>
   {state==='unavailable'||state==='failed'?<Body role="status" color="muted">{state==='unavailable'?'الحملة غير متاحة للمشاركة حاليًا.':'تعذر التحقق من الحملة.'}</Body>:null}
   <Button compact variant="secondary" disabled={state==='loading'} onPress={()=>setState('loading')}>
    {state==='loading'?'جارٍ التحقق…':state==='closed'?'عرض رابط الحملة':'إعادة التحقق'}
   </Button>
  </>}
 </Stack>;
}

function GrowthTip({client,session,storeId,days,onOpenStock,onOpenOrders}:Pick<Props,'client'|'session'|'storeId'|'onOpenStock'|'onOpenOrders'>&{days:MarketingDays}){
 const [snapshot,setSnapshot]=useState<StoreStockPriorities|null>();
 useEffect(()=>{
  let live=true;
  void client.storeStockPriorities(session,storeId,days).then(
   value=>{if(live)setSnapshot(value)},()=>{if(live)setSnapshot(null)});
  return ()=>{live=false};
 },[client,session,storeId,days]);
 if(snapshot===null)return <Body color="muted">تعذرت قراءة مؤشرات المتجر. يمكنك تحديث النتائج.</Body>;
 if(!snapshot)return null;
 const {counts,topItems}=snapshot.performance;
 const item=snapshot.priorities[0];
 const cancelled=counts.cancelled+counts.rejected>counts.completed;
 const top=topItems[0];
 const tip=item?`راجع مخزون «${item.title}» قبل الترويج. ظهر في ${item.orderCount} طلب مكتمل والمتبقي ${item.stockQty} ${item.unit}.`
  :cancelled?`راجع أسباب الإلغاء والرفض قبل توسيع العرض. أُلغي ${counts.cancelled} ورُفض ${counts.rejected} واكتمل ${counts.completed}.`
  :top?`ظهر «${top.title}» في ${top.orderCount} طلب مكتمل. تأكد من توفره وفكّر في مشاركة رابط المتجر.`:null;
 if(!tip)return null;
 const periodLabel=days===7?'آخر 7 أيام':'آخر 30 يومًا';
 return <Stack gap="xs">
  <Banner tone="info">{`من جميع طلبات المتجر خلال ${periodLabel} · ${tip}`}</Banner>
  {item&&onOpenStock?<Button compact variant="tonal" onPress={()=>onOpenStock(item.itemId)}>{`مراجعة مخزون ${item.title}`}</Button>:
   cancelled&&onOpenOrders?<Button compact variant="tonal" onPress={onOpenOrders}>مراجعة الطلبات</Button>:
   top&&onOpenStock?<Button compact variant="secondary" onPress={()=>onOpenStock(top.itemId)}>{`مراجعة مخزون ${top.title}`}</Button>:null}
 </Stack>;
}

function Results({client,session,storeId,active,onOpenStock,onOpenOrders}:Props){
 const [days,setDays]=useState<MarketingDays>(7),[data,setData]=useState<MarketingResults|null>(null);
 const [names,setNames]=useState<StoreMarketingCampaign[]>([]),[namesError,setNamesError]=useState(false),[error,setError]=useState(false),[revision,setRevision]=useState(0);
 useEffect(()=>{
  if(!active)return;
  void revision;
  let live=true;setData(null);setError(false);setNamesError(false);
  void Promise.allSettled([client.storeMarketingResults(session,storeId,days),client.storeCampaigns(session,storeId)])
   .then(([r,c])=>{
    if(!live)return;
    if(c.status==='fulfilled')setNames(c.value);
    else{setNames([]);setNamesError(true)}
    if(r.status==='fulfilled')setData(r.value);
    else setError(true);
   });
  return ()=>{live=false};
 },[client,session,storeId,days,active,revision]);
 return <Card gap="md">
  <SectionTitle>نتائج الكوبونات المرتبطة بالحملات</SectionTitle>
  <Body color="muted">طلبات مكتملة حسب تاريخ إنشائها. يختار العميل ربط الطلب بالحملة عند الدفع. قد يستخدم الكوبون مباشرة، وربط الرابط لا يثبت سبب الشراء.</Body>
  <Stack flexDirection="row" gap="sm">
   {([7,30] as const).map(n=><Button key={n} compact selected={days===n} variant={days===n?'tonal':'secondary'} onPress={()=>setDays(n)}>آخر {n} يومًا</Button>)}
  </Stack>
  {active?<GrowthTip key={[storeId,days,revision].join('-')} client={client} session={session} storeId={storeId} days={days} onOpenStock={onOpenStock} onOpenOrders={onOpenOrders}/>:null}
  {namesError&&!error?<Banner tone="warning" role="status">تعذّرت قراءة أسماء الحملات. تظهر الأرقام المتاحة مع تسمية عامة.</Banner>:null}
  {error?<Banner tone="warning">تعذرت قراءة النتائج.</Banner>:!data||data.days!==days?<Body role="status">جارٍ التحميل…</Body>:
   data.rows.length===0?<Body color="muted">لا توجد طلبات مكتملة مرتبطة في الفترة.</Body>:
   data.rows.map(r=><Stack key={r.campaignId+'-'+r.currency} gap="xs" padding="md" borderWidth={1} borderColor="border" radius="control">
    <Body emphasis="strong">{names.find(c=>c.id===r.campaignId)?.title??'حملة'}</Body>
    <Body>{r.completedOrders} طلب مكتمل بالكوبون</Body>
    <Body>طلبات اختار أصحابها ربطها بالحملة · {r.linkedOrders}</Body>
    <Body color="muted">عملاء عائدون استخدموا الكوبون · {r.returningCustomers}</Body>
    <Body>قيمة الطلبات {formatMoney(r.salesMinor,r.currency)}</Body>
    <Body color="muted">خصم المتجر عند الطلب {formatMoney(r.discountMinor,r.currency)}</Body>
    <Body>تسويات مطابقة قبل الاسترداد · {r.settledOrders} طلب · {formatMoney(r.settledMinor,r.currency)}</Body>
    {r.completedOrders>r.settledOrders?<Body color="muted">طلبات بلا تسوية مطابقة · {r.completedOrders-r.settledOrders}</Body>:null}
    <Body>استردادات مسجلة · {r.refundedOrders} طلب · {formatMoney(r.refundMinor,r.currency)}</Body>
    {r.refundedOrders>0?<Body color="muted">راجع أسباب الاسترداد قبل تكرار العرض.</Body>:r.completedOrders>r.settledOrders?<Body color="muted">بعض الطلبات بلا تسوية مطابقة. راجعها قبل تقييم العرض.</Body>:null}
   </Stack>)}
  <Button variant="secondary" compact onPress={()=>setRevision(n=>n+1)}>تحديث النتائج</Button>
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
