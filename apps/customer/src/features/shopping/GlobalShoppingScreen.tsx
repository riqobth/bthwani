import {uuid} from 'expo';
import {useCallback,useEffect,useRef,useState} from 'react';
import {formatMoney,parcelQuoteTimeLabel,ServiceError,type ActiveServiceArea,type Session,type ShoppingDestinationInput,type ShoppingRequest,type ShoppingSite} from '@bthwani/api-client';
import type {Client} from '@bthwani/ui-expo/delivery-board';
import Feather from '@expo/vector-icons/Feather';
import {Banner,Body,Button,Card,EmptyState,Field,Row,SectionTitle,SkeletonCard,Stack} from '@bthwani/ui-expo/components';
import {useDesignTheme} from '@bthwani/ui-expo/theme';
import {clearShoppingCheckpoint,readShoppingCheckpoint,saveShoppingCheckpoint,upgradeShoppingCheckpoint,type ShoppingCheckpoint} from './shopping-checkpoint';
import {shoppingDestinationFingerprint,shoppingFingerprint} from './shopping-fingerprint';
import {useServiceAddresses} from '../addresses/ServiceAddressChoices';
import {LegacyDeliveryConfirmation,ShoppingDeliveries} from './ShoppingDeliveries';
import {ShoppingDestinationPicker} from './ShoppingDestinationPicker';

const labels:Record<string,string>={
 draft:'بانتظار المراجعة',quoted:'عرض بانتظار موافقتك',accepted:'تم قبول العرض',
 purchasing:'جارٍ الشراء',purchase_unknown:'نتيجة الشراء قيد التحقق',purchased:'تم الشراء',
 received_hub:'وصل إلى المركز',grouped_assigned:'أُسند للتوصيل المحلي',delivered:'تم التسليم',delivery_unverified:'تسليم سابق يحتاج تأكيدك',
 group_assignment_unverified:'إسناد سابق يحتاج التحقق من العهدة',legacy_delivery_confirmed:'أكدت استلام الطلب السابق',
 legacy_hub_unverified:'الطرد في المركز وتحتاج بياناته السابقة للمراجعة',cancelled:'ملغي',
};

export function GlobalShoppingScreen({client,session,scope,person}:{client:Client;session:Session;scope:string;person:number}){
 const theme=useDesignTheme();
 const [items,setItems]=useState<ShoppingRequest[]>([]);
 const [before,setBefore]=useState<number>();
 const [previous,setPrevious]=useState<(number|undefined)[]>([]);
 const [checkpoint,setCheckpoint]=useState<ShoppingCheckpoint>();
 const [creating,setCreating]=useState(false);
 const [sites,setSites]=useState<ShoppingSite[]>([]),[siteId,setSiteId]=useState<number>(),[sitesError,setSitesError]=useState(false);
 const loadSites=useCallback(()=>{setSitesError(false);void client.shoppingSites().then(rows=>{if(alive.current)setSites(rows)},()=>{if(alive.current)setSitesError(true)})},[client]);
 const [url,setUrl]=useState(''),[options,setOptions]=useState(''),[quantity,setQuantity]=useState('1');
 const [fieldErrors,setFieldErrors]=useState<{url?:string;options?:string;quantity?:string;destination?:string}>({});
 const [destination,setDestination]=useState<ShoppingDestinationInput>();
 const [attachId,setAttachId]=useState<number>(),[attachDestination,setAttachDestination]=useState<ShoppingDestinationInput>();
 const [areas,setAreas]=useState<ActiveServiceArea[]>([]),[areaError,setAreaError]=useState(false);
 const {addresses,failed:addressError,retry:retryAddresses}=useServiceAddresses(client,session);
 const [message,setMessage]=useState(''),[busy,setBusy]=useState(false),[blocked,setBlocked]=useState(true);
 const [loadedOnce,setLoadedOnce]=useState(false);
 const writing=useRef(false),alive=useRef(false);
 const loadAreas=useCallback(()=>{
  setAreaError(false);
  void client.listActiveServiceAreas().then(rows=>{if(alive.current)setAreas(rows)},()=>{if(alive.current){setAreas([]);setAreaError(true)}});
 },[client]);
 const load=useCallback(async(cursor?:number)=>{
  const rows=await client.customerShoppingRequests(session,cursor);
  if(alive.current){setItems(rows);setLoadedOnce(true)}
  return rows;
 },[client,session]);
 const recover=useCallback(async()=>{
  const saved=readShoppingCheckpoint(scope,person);
  if(alive.current)setCheckpoint(saved);
  if(!saved)return;
  try{
   const found=await client.customerShoppingRequestByKey(session,saved.requestId);
   clearShoppingCheckpoint(scope,person,saved.requestId);
   if(alive.current){
    setMessage('تم العثور على الطلب المحفوظ رقم '+found.id+'.');
    setCheckpoint(readShoppingCheckpoint(scope,person));
   }
  }catch(error){
   if(error instanceof ServiceError&&error.status===404){
    if(alive.current)setMessage('لم تتأكد نتيجة الإرسال السابق. أدخل البيانات الأصلية لإعادة محاولة الطلب نفسه.');
   }else throw error;
  }
 },[client,session,scope,person]);
 const initialize=useCallback(async()=>{
  setBlocked(true);
  try{await recover();await load();if(alive.current)setBlocked(false)}
  catch{if(alive.current)setMessage('تعذر التحقق من الطلبات أو استعادة الإرسال السابق. أعد التحقق.')}
 },[recover,load]);
 useEffect(()=>{
  alive.current=true;loadAreas();loadSites();void initialize();
  return ()=>{alive.current=false};
 },[initialize,loadAreas,loadSites]);
 const [siteError,setSiteError]=useState(false);
 const optionsCount=Array.from(options.trim()).length;
 const parsedQuantity=Number(quantity);
 const validStepperQuantity=Number.isSafeInteger(parsedQuantity)&&parsedQuantity>=1;
 function stepQuantity(delta:number){
  const base=validStepperQuantity?parsedQuantity:1;
  const next=Math.max(1,base+delta);
  setQuantity(String(next));
  setFieldErrors(current=>current.quantity?{...current,quantity:undefined}:current);
 }
 async function submit(){
  const qty=Number(quantity),productUrl=url.trim(),optionsText=options.trim();
  const nextErrors:{url?:string;options?:string;quantity?:string;destination?:string}={};
  const selected=sites.find(s=>s.id===siteId);
  if(!selected){setSiteError(true);return}
  if(!productUrl)nextErrors.url='أدخل رابط المنتج.';
  else {
   try {const parsed=new URL(productUrl);if(parsed.protocol!=='https:'||parsed.username||parsed.password||parsed.port||productUrl.length>2048||!(parsed.hostname===selected.domain||parsed.hostname.endsWith('.'+selected.domain)))nextErrors.url='أدخل رابطًا آمنًا من الموقع المحدد.'}
   catch{nextErrors.url='أدخل رابطًا صحيحًا من الموقع المحدد.'}
  }
  if(Array.from(optionsText).length>500)nextErrors.options='يجب ألا تتجاوز الخيارات 500 حرف.';
  if(!Number.isSafeInteger(qty)||qty<1)nextErrors.quantity='أدخل كمية صحيحة أكبر من أو تساوي 1.';
  if(!destination)nextErrors.destination='اختر وجهة التسليم لإصدار عرض السعر.';
  if(Object.keys(nextErrors).length>0||!destination){
   setFieldErrors(nextErrors);
   setMessage('');
   return;
  }
  setFieldErrors({});
  if(writing.current)return;
  writing.current=true;setBusy(true);setMessage('');
  let newKey:string|undefined;
  try{
   const requestId=checkpoint?.requestId??uuid.v4();
   const fingerprint=await shoppingDestinationFingerprint(requestId,productUrl,optionsText,qty,destination);
   const expected=checkpoint?.version===2?fingerprint:await shoppingFingerprint(requestId,productUrl,optionsText,qty);
   if(checkpoint&&checkpoint.fingerprint!==expected){
    setMessage('البيانات تختلف عن الطلب السابق. أعد إدخال البيانات الأصلية.');return;
   }
   if(!checkpoint){
    const saved:ShoppingCheckpoint={requestId,fingerprint,version:2};
    saveShoppingCheckpoint(scope,person,saved);newKey=requestId;setCheckpoint(saved);
   }else if(checkpoint.version!==2){
    const saved:ShoppingCheckpoint={requestId,fingerprint,version:2};
    upgradeShoppingCheckpoint(scope,person,checkpoint,saved);setCheckpoint(saved);
   }
   const result=await client.createShoppingRequest(session,{requestId,productUrl,optionsText,quantity:qty,destination,siteId:selected.id});
   clearShoppingCheckpoint(scope,person,requestId);
   if(!alive.current)return;
   setCheckpoint(readShoppingCheckpoint(scope,person));setUrl('');setSiteId(undefined);setOptions('');setQuantity('1');setDestination(undefined);setCreating(false);
   setMessage('تم إرسال الطلب رقم '+result.id+'.');setBefore(undefined);setPrevious([]);
   try{await load()}catch{setBlocked(true);setMessage('تم الإرسال. تعذر تحديث القائمة، أعد التحقق.')}
  }catch(error){
   if(error instanceof ServiceError&&error.status===400&&newKey){
    clearShoppingCheckpoint(scope,person,newKey);
    if(alive.current)setCheckpoint(readShoppingCheckpoint(scope,person));
   }
   if(alive.current)setMessage(error instanceof ServiceError&&error.status===400
    ?'لم تُقبل البيانات. تحقق من الرابط والكمية، ثم أعد التحقق من الطلب المحفوظ.'
    :'لم تتأكد نتيجة الإرسال. تحقّق من الطلب المحفوظ قبل إعادة المحاولة.');
  }finally{writing.current=false;if(alive.current)setBusy(false)}
 }
 async function attach(row:ShoppingRequest){
  if(writing.current||!attachDestination)return;
  writing.current=true;setBusy(true);setMessage('');
  try{
   await client.attachShoppingDestination(session,row.id,{revision:row.revision,destination:attachDestination});
   setMessage('حُفظت وجهة التسليم. يلزم إصدار عرض جديد.');
  }catch{setMessage('تعذر تأكيد حفظ الوجهة. حدّث حالة الطلب قبل إعادة المحاولة.')}
  try{
   const rows=await load(before);
   if(rows.find(r=>r.id===row.id)?.destination){
    setAttachId(undefined);setAttachDestination(undefined);setMessage('تم التحقق من حفظ وجهة التسليم. يلزم عرض جديد.');
   }
  }catch{setBlocked(true);setItems([]);setMessage('تعذر تحديث الطلب. أعد التحقق قبل المتابعة.')}
  finally{writing.current=false;if(alive.current)setBusy(false)}
 }
 async function action(row:ShoppingRequest,kind:'accept'|'cancel'){
  if(writing.current)return;
  writing.current=true;setBusy(true);setMessage('');
  let uncertain=false;
  try{
   if(kind==='accept'&&row.quote)await client.acceptShoppingQuote(session,row.id,{revision:row.revision,quoteRevision:row.quote.revision});
   else if(kind==='cancel')await client.cancelShoppingRequest(session,row.id,row.revision);
   setMessage(kind==='accept'?'تم قبول العرض.':'تم إلغاء الطلب.');
  }catch{uncertain=true}
  try{
   const rows=await load(before),current=rows.find(item=>item.id===row.id);
   if(uncertain){
    const confirmed=kind==='cancel'?current?.state==='cancelled':
     !!row.quote&&current?.acceptedQuoteRevision===row.quote.revision;
    setMessage(confirmed?(kind==='accept'?'تم التحقق من قبول العرض.':'تم التحقق من إلغاء الطلب.'):
     'تعذر تأكيد العملية. راجع الحالة المحدثة قبل المحاولة مجددًا.');
   }
  }catch{
   if(alive.current){setBlocked(true);setItems([]);setMessage('تعذر تحديث حالة الطلب. أعد التحقق قبل المتابعة.')}
  }finally{
   writing.current=false;if(alive.current)setBusy(false);
  }
 }
 async function move(cursor:number|undefined,history:(number|undefined)[]){
  if(writing.current)return;
  setBusy(true);
  try{await load(cursor);setBefore(cursor);setPrevious(history)}
  catch{setMessage('تعذر تحميل الصفحة. أعد المحاولة.')}
  finally{setBusy(false)}
 }
 return <Stack padding="lg" gap="md">
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {areaError?<Button variant="secondary" onPress={loadAreas}>إعادة تحميل مناطق التسليم</Button>:null}
  {addressError?<Button variant="secondary" onPress={retryAddresses}>إعادة تحميل العناوين المحفوظة</Button>:null}
  {blocked&&!loadedOnce&&!message?<Stack gap="sm" testID="global-shopping-loading">
   <Body role="status" color="muted">جارٍ تحميل طلبات التسوق العالمي…</Body>
   <SkeletonCard lines={3}/>
  </Stack>:null}
  {blocked||checkpoint?<Button variant="secondary" disabled={busy} onPress={()=>void initialize()}>التحقق من الطلبات المحفوظة</Button>:null}
  {!blocked&&!checkpoint&&!creating&&items.length>0?
   <Button variant="primary" disabled={busy} onPress={()=>setCreating(true)}>طلب تسوق جديد</Button>:null}
  {!blocked&&!checkpoint&&items.length===0?<EmptyState
   icon={<Feather name="shopping-bag" size={24} color={theme.accent}/>}
   role="status"
   title="لا توجد طلبات تسوق عالمي بعد"
   description="أضف رابط المنتج وخياراته والكمية ووجهة التسليم لنراجع الطلب ونرسل لك عرض سعر واضح قبل أي التزام."/>:null}
  {!blocked&&(creating||checkpoint||items.length===0)?<Card testID="global-shopping-form"><Stack gap="sm">
   <SectionTitle>طلب تسوق جديد</SectionTitle>
   <Banner tone="info">
    <Body>تُراجع تفاصيل المنتج والشحن الدولي والرسوم والتوصيل المحلي وموعد التسليم المتوقع بتوقيت اليمن ضمن عرض السعر قبل موافقتك.</Body>
   </Banner>
   <Stack gap="xs">
    <Body emphasis="strong">اختر الموقع العالمي</Body>
    {sitesError?<Button variant="secondary" onPress={loadSites}>إعادة تحميل المواقع</Button>:null}
    {!sitesError&&sites.length===0?<Body color="muted">لا توجد مواقع متاحة حاليًا.</Body>:null}
    <Row gap="sm">{sites.map(site=><Button key={site.id} variant={siteId===site.id?'primary':'secondary'} onPress={()=>{setSiteId(site.id);setSiteError(false)}}>{site.name}</Button>)}</Row>
    {siteError?<Body role="alert" color="warning">اختر موقعًا أولًا.</Body>:null}
   </Stack>
   <Stack gap="xs">
    <Field label="رابط المنتج" value={url} maxLength={2048} onChangeText={value=>{setUrl(value);if(fieldErrors.url)setFieldErrors(current=>({...current,url:undefined}))}} placeholder="https://..." autoCapitalize="none"/>
    {fieldErrors.url?<Body role="alert" color="warning">{fieldErrors.url}</Body>:null}
   </Stack>
   <Stack gap="xs">
    <Field label="الخيارات (اللون، المقاس أو وصف إضافي)" value={options} maxLength={500} onChangeText={value=>{setOptions(value);if(fieldErrors.options)setFieldErrors(current=>({...current,options:undefined}))}} placeholder="اللون أو المقاس"/>
    <Body color="muted">{`${optionsCount} / 500 حرف`}</Body>
    {fieldErrors.options?<Body role="alert" color="warning">{fieldErrors.options}</Body>:null}
   </Stack>
   <Stack gap="xs">
    <Row gap="sm" alignItems="flex-end">
     <Button variant="secondary" compact touchTarget aria-label="إنقاص الكمية" disabled={busy||(validStepperQuantity&&parsedQuantity<=1)} onPress={()=>stepQuantity(-1)}>−</Button>
     <Stack flex={1}>
      <Field label="الكمية" value={quantity} onChangeText={value=>{setQuantity(value);if(fieldErrors.quantity)setFieldErrors(current=>({...current,quantity:undefined}))}} keyboardType="number-pad"/>
     </Stack>
     <Button variant="secondary" compact touchTarget aria-label="زيادة الكمية" disabled={busy} onPress={()=>stepQuantity(1)}>+</Button>
    </Row>
    {fieldErrors.quantity?<Body role="alert" color="warning">{fieldErrors.quantity}</Body>:null}
   </Stack>
   <Stack gap="xs">
    <ShoppingDestinationPicker {...{addresses,areas}} value={destination} onChange={value=>{setDestination(value);if(fieldErrors.destination)setFieldErrors(current=>({...current,destination:undefined}))}} disabled={busy}/>
    {fieldErrors.destination?<Body role="alert" color="warning">{fieldErrors.destination}</Body>:null}
   </Stack>
   <Button variant="primary" disabled={busy} onPress={()=>void submit()}>{checkpoint?'إعادة محاولة الطلب نفسه':'إرسال الطلب'}</Button>
   {creating&&!checkpoint?<Button variant="ghost" disabled={busy} onPress={()=>{setCreating(false);setUrl('');setOptions('');setQuantity('1');setDestination(undefined);setFieldErrors({})}}>إغلاق النموذج</Button>:null}
  </Stack></Card>:null}
  <ShoppingDeliveries key={scope} {...{client,session,scope}} onChanged={()=>load(before)}/>
  {items.map(row=><Card key={row.id}><Stack gap="sm">
   <Body emphasis="strong">{'طلب رقم '+row.id+' · '+labels[row.state]}</Body>
   {row.siteName?<Body>{row.siteName}</Body>:null}<Body>{row.productUrl}</Body><Body>{'الكمية: '+row.quantity+' · '+row.optionsText}</Body>
   {row.destination?<Body>{'وجهة التسليم · '+row.destination.cityName+' — '+row.destination.serviceAreaName+' · '+row.destination.address+' · '+row.destination.recipientName}</Body>:null}
   {row.state==='delivery_unverified'?<LegacyDeliveryConfirmation key={row.id+':'+row.revision} {...{client,session,scope}} id={row.id} revision={row.revision} onChanged={()=>load(before)}/>:null}
   {!row.destination&&['draft','quoted','accepted'].includes(row.state)?
    attachId===row.id?<Stack gap="sm">
     <ShoppingDestinationPicker {...{addresses,areas}} value={attachDestination} onChange={setAttachDestination} disabled={busy}/>
     <Button disabled={busy||!attachDestination} onPress={()=>void attach(row)}>حفظ الوجهة وطلب عرض جديد</Button>
     <Button variant="ghost" disabled={busy} onPress={()=>{setAttachId(undefined);setAttachDestination(undefined)}}>إغلاق</Button>
    </Stack>:<Button variant="secondary" disabled={busy||blocked} onPress={()=>{setAttachId(row.id);setAttachDestination(undefined)}}>إضافة وجهة التسليم</Button>:null}
   {row.quote&&row.state!=='draft'?<Stack gap="xs">
    <Body>{'تكلفة المنتج · '+formatMoney(row.quote.productMinor,row.quote.currency)}</Body>
    <Body>{'الشحن الدولي · '+formatMoney(row.quote.internationalShipMinor,row.quote.currency)}</Body>
    <Body>{'الرسوم والضرائب · '+formatMoney(row.quote.dutiesFeesMinor,row.quote.currency)}</Body>
    <Body>{'التوصيل المحلي · '+formatMoney(row.quote.localDeliveryMinor,row.quote.currency)}</Body>
    <Body emphasis="strong">{'الإجمالي · '+formatMoney(row.quote.productMinor+row.quote.internationalShipMinor+row.quote.dutiesFeesMinor+row.quote.localDeliveryMinor,row.quote.currency)}</Body>
    <Body>{'صلاحية العرض حتى '+new Date(row.quote.expiresAt).toLocaleString('ar')}</Body>
    <Body>{row.quote.estimatedDeliveryAt?'التسليم المتوقع بتوقيت اليمن · '+parcelQuoteTimeLabel(row.quote.estimatedDeliveryAt):'موعد التسليم غير محدد. يلزم عرض جديد.'}</Body>
    {row.state==='quoted'&&row.destination?<Button variant="primary" disabled={busy||blocked||!row.quote.estimatedDeliveryAt||
      Date.parse(row.quote.expiresAt)<=Date.now()||Date.parse(row.quote.estimatedDeliveryAt)<=Date.now()} onPress={()=>void action(row,'accept')}>قبول العرض المعروض</Button>:null}
   </Stack>:null}
   {['draft','quoted','accepted'].includes(row.state)?<Button variant="secondary" disabled={busy||blocked} onPress={()=>void action(row,'cancel')}>إلغاء الطلب</Button>:null}
  </Stack></Card>)}
  {items.length===50?<Button variant="secondary" disabled={busy} onPress={()=>void move(items.at(-1)?.id,[...previous,before])}>الصفحة التالية</Button>:null}
  {previous.length?<Button variant="ghost" disabled={busy} onPress={()=>void move(previous.at(-1),previous.slice(0,-1))}>الصفحة السابقة</Button>:null}
 </Stack>;
}
