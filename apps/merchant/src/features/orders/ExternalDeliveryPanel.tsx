import {useState} from 'react';
import {Pressable} from 'react-native';
import {
 formatMoney,
 isDefiniteWriteRejection,
 type ExternalDelivery,
 type ProductClient,
 type Session,
} from '@bthwani/api-client';
import {
 Badge,
 Banner,
 Body,
 Button,
 Card,
 Field,
 Row,
 SectionTitle,
 Stack,
} from '@bthwani/ui/components';
import {merchantRequestId,supportsMerchantRequestId} from '../../commands/request-id';

const STATE_LABELS:Record<ExternalDelivery['state'],string>={
 quoted:'بانتظار التأكيد',
 confirmed:'مؤكد للتوصيل',
 cancelled:'ملغي',
};

const STATE_TONES:Record<ExternalDelivery['state'],'warning'|'success'|'neutral'>={
 quoted:'warning',
 confirmed:'success',
 cancelled:'neutral',
};

export type ExternalDeliveryPanelProps={
 client:ProductClient;
 session:Session;
 storeId:number;
 storeName:string;
 storeCity?:string;
 storeAddress?:string;
};

function parsePositiveId(raw:string):number|null{
 const trimmed=raw.trim();
 if(!/^[1-9][0-9]*$/.test(trimmed))return null;
 const n=Number(trimmed);
 return Number.isSafeInteger(n)&&n>=1?n:null;
}

function parseDistance(raw:string):number|null{
 const trimmed=raw.trim();
 if(!/^[0-9]+$/.test(trimmed))return null;
 const n=Number(trimmed);
 return Number.isInteger(n)&&n>=0&&n<=200000?n:null;
}

function parseOptionalCoord(raw:string,min:number,max:number):number|null|'invalid'{
 const trimmed=raw.trim();
 if(trimmed==='')return null;
 const n=Number(trimmed);
 if(!Number.isFinite(n)||n<min||n>max)return 'invalid';
 return n;
}

export function ExternalDeliveryPanel({
 client,
 session,
 storeId,
 storeName,
 storeCity='',
 storeAddress='',
}:ExternalDeliveryPanelProps){
 const [pickupCity,setPickupCity]=useState(storeCity);
 const [pickupAddress,setPickupAddress]=useState(storeAddress);
 const [recipientName,setRecipientName]=useState('');
 const [recipientPhone,setRecipientPhone]=useState('');
 const [dropoffAddress,setDropoffAddress]=useState('');
 const [dropoffLat,setDropoffLat]=useState('');
 const [dropoffLng,setDropoffLng]=useState('');
 const [distanceMeters,setDistanceMeters]=useState('2500');
 const [lookupId,setLookupId]=useState('');
 const [cancelReason,setCancelReason]=useState('');
 const [consentConfirmed,setConsentConfirmed]=useState(false);
 const [delivery,setDelivery]=useState<ExternalDelivery|null>(null);
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');

 async function handleQuote(){
  if(busy)return;
  setError('');setNotice('');
  const city=pickupCity.trim();
  const pickup=pickupAddress.trim();
  const recipient=recipientName.trim();
  const phone=recipientPhone.trim();
  const dropoff=dropoffAddress.trim();
  const dist=parseDistance(distanceMeters);
  const lat=parseOptionalCoord(dropoffLat,-90,90);
  const lng=parseOptionalCoord(dropoffLng,-180,180);

  if(!city||!pickup||!recipient||phone.length<6||!dropoff||dist===null){
   setError('تحقق من حقول الاستلام والمستلم والعنوان والمسافة (0 إلى 200000 متر).');
   return;
  }
  if(lat==='invalid'||lng==='invalid'||((lat===null)!==(lng===null))){
   setError('أدخل خط العرض وخط الطول معًا بقيم صحيحة، أو اتركهما فارغين.');
   return;
  }
  if(!supportsMerchantRequestId()){
   setError('المتصفح الحالي لا يدعم إنشاء معرّف طلب آمن.');
   return;
  }

  setBusy(true);
  try{
   const result=await client.quoteExternalDelivery(session,storeId,{
    requestId:merchantRequestId(),
    pickupStoreName:storeName.trim()||undefined,
    pickupCity:city,
    pickupAddress:pickup,
    recipientName:recipient,
    recipientPhone:phone,
    dropoffAddress:dropoff,
    ...(lat!==null&&lng!==null?{dropoffLat:lat,dropoffLng:lng}:{}),
    distanceMeters:dist,
    currency:'YER',
   });
   setDelivery(result);
   setLookupId(String(result.id));
   setConsentConfirmed(false);
   setCancelReason('');
   setNotice('تم حساب رسوم التوصيل الخارجي بنجاح. راجع التفاصيل وأكّد الموافقة للمتابعة.');
  }catch(e){
   setError(isDefiniteWriteRejection(e)?'تعذّر إنشاء تسعيرة التوصيل. تحقق من البيانات المدخلة.':'لم تتأكد نتيجة التسعيرة. أعد المحاولة بعد التحقق.');
  }finally{
   setBusy(false);
  }
 }

 async function handleLookup(){
  if(busy)return;
  setError('');setNotice('');
  const id=parsePositiveId(lookupId);
  if(!id){
   setError('أدخل رقم طلب توصيل خارجي صحيحًا.');
   return;
  }
  setBusy(true);
  try{
   const result=await client.readExternalDelivery(session,storeId,id);
   setDelivery(result);
   setConsentConfirmed(result.consentConfirmed);
   setCancelReason('');
  }catch{
   setError('تعذّر العثور على طلب التوصيل الخارجي بهذا الرقم.');
  }finally{
   setBusy(false);
  }
 }

 async function handleConfirm(){
  if(busy||!delivery||delivery.state!=='quoted'||!consentConfirmed)return;
  setError('');setNotice('');
  setBusy(true);
  try{
   const result=await client.confirmExternalDelivery(session,storeId,delivery.id,{
    expectedRevision:delivery.revision,
    consentConfirmed:true,
   });
   setDelivery(result);
   setNotice('تم تأكيد طلب التوصيل الخارجي.');
  }catch(e){
   setError(isDefiniteWriteRejection(e)?'تغيّرت حالة الطلب أو تعذّر التأكيد. أعد قراءة الطلب قبل المتابعة.':'لم تتأكد نتيجة التأكيد. حدّث بيانات الطلب للتحقق.');
  }finally{
   setBusy(false);
  }
 }

 async function handleCancel(){
  if(busy||!delivery||delivery.state==='cancelled')return;
  setError('');setNotice('');
  setBusy(true);
  try{
   const trimmedReason=cancelReason.trim();
   const result=await client.cancelExternalDelivery(session,storeId,delivery.id,{
    expectedRevision:delivery.revision,
    reason:trimmedReason||undefined,
   });
   setDelivery(result);
   setCancelReason('');
   setNotice('تم إلغاء طلب التوصيل الخارجي.');
  }catch(e){
   setError(isDefiniteWriteRejection(e)?'تغيّرت حالة الطلب أو تعذّر الإلغاء. أعد قراءة الطلب قبل المتابعة.':'لم تتأكد نتيجة الإلغاء. حدّث بيانات الطلب للتحقق.');
  }finally{
   setBusy(false);
  }
 }

 return (
  <Card gap="md" padding="lg" testID="merchant-external-delivery">
   <Stack gap="xs">
    <SectionTitle>توصيل طلب خارجي</SectionTitle>
    <Body color="muted">
     اطلب تسعيرة توصيل وتنفيذه لطلب أُنجز خارج منصة بثواني.
    </Body>
    <Banner tone="info" role="status">
     لا تُسجّل قيمة البضاعة الخارجية ضمن مبيعات بثواني؛ الخدمة مخصصة لحساب رسوم التوصيل فقط.
    </Banner>
   </Stack>

   {error?<Banner tone="danger" role="alert">{error}</Banner>:null}
   {notice?<Banner tone="success" role="status">{notice}</Banner>:null}

   <Stack gap="sm">
    <Body emphasis="strong">متابعة طلب توصيل سابق</Body>
    <Row gap="sm" alignItems="flex-end" flexWrap="wrap">
     <Stack flex={1}>
      <Field
       label="رقم طلب التوصيل الخارجي"
       value={lookupId}
       disabled={busy}
       onChangeText={setLookupId}
       placeholder="مثال: 1"
      />
     </Stack>
     <Button variant="secondary" disabled={busy} onPress={()=>void handleLookup()}>
      بحث برقم التوصيل
     </Button>
    </Row>
   </Stack>

   {delivery?(
    <Card gap="sm" padding="md" testID="merchant-external-delivery-result">
     <Row gap="sm" alignItems="center" justifyContent="space-between" flexWrap="wrap">
      <Body emphasis="strong">{`طلب توصيل #${delivery.id}`}</Body>
      <Badge tone={STATE_TONES[delivery.state]}>{STATE_LABELS[delivery.state]}</Badge>
     </Row>
     <Body emphasis="strong">
      {`رسوم التوصيل: ${formatMoney(delivery.quotedFeeMinor,delivery.currency)}`}
     </Body>
     <Body size="caption" color="muted">
      ملاحظة: المبلغ أعلاه رسوم توصيل فقط، ولا يشمل قيمة البضاعة الخارجية ولا يُحتسب كمبيعات في بثواني.
     </Body>
     <Body>{`المتجر (الاستلام): ${delivery.pickupStoreName} — ${delivery.pickupCity}، ${delivery.pickupAddress}`}</Body>
     <Body>{`المستلم: ${delivery.recipientName} (${delivery.recipientPhone})`}</Body>
     <Body>{`عنوان التسليم: ${delivery.dropoffAddress}`}</Body>
     <Body color="muted">{`المسافة: ${delivery.distanceMeters} متر · الإصدار: ${delivery.revision}`}</Body>
     {delivery.cancelReason?<Body color="muted">{`سبب الإلغاء: ${delivery.cancelReason}`}</Body>:null}

     {delivery.state==='quoted'?(
      <Stack gap="sm">
       <Pressable
        accessibilityRole="checkbox"
        aria-checked={consentConfirmed}
        accessibilityState={{checked:consentConfirmed}}
        accessibilityLabel="أوافق على رسوم التوصيل الموضحة وأقر بأن قيمة البضاعة الخارجية خارج مبيعات بثواني"
        disabled={busy}
        onPress={()=>setConsentConfirmed(!consentConfirmed)}
       >
        <Row gap="sm" alignItems="center">
         <Badge tone={consentConfirmed?'success':'neutral'}>
          {consentConfirmed?'✓':' '}
         </Badge>
         <Body>
          أوافق على رسوم التوصيل الموضحة وأقر بأن قيمة البضاعة الخارجية لا تُسجّل كمبيعات في بثواني.
         </Body>
        </Row>
       </Pressable>
       <Button
        variant="primary"
        disabled={busy||!consentConfirmed}
        onPress={()=>void handleConfirm()}
       >
        تأكيد التوصيل
       </Button>
      </Stack>
     ):null}

     {delivery.state!=='cancelled'?(
      <Stack gap="sm">
       <Field
        label="سبب الإلغاء (اختياري)"
        value={cancelReason}
        maxLength={240}
        disabled={busy}
        onChangeText={setCancelReason}
        placeholder="مثال: تراجع العميل عن الطلب"
       />
       <Button variant="ghost" disabled={busy} onPress={()=>void handleCancel()}>
        إلغاء التوصيل
       </Button>
      </Stack>
     ):null}
    </Card>
   ):null}

   <Stack gap="sm">
    <Body emphasis="strong">{`طلب تسعيرة جديدة — ${storeName}`}</Body>
    <Row gap="sm" flexWrap="wrap">
     <Stack flex={1}>
      <Field label="مدينة الاستلام" value={pickupCity} maxLength={80} disabled={busy} onChangeText={setPickupCity}/>
     </Stack>
     <Stack flex={1}>
      <Field label="عنوان الاستلام" value={pickupAddress} maxLength={240} disabled={busy} onChangeText={setPickupAddress}/>
     </Stack>
    </Row>
    <Row gap="sm" flexWrap="wrap">
     <Stack flex={1}>
      <Field label="اسم المستلم" value={recipientName} maxLength={120} disabled={busy} onChangeText={setRecipientName}/>
     </Stack>
     <Stack flex={1}>
      <Field label="هاتف المستلم" value={recipientPhone} maxLength={32} disabled={busy} onChangeText={setRecipientPhone}/>
     </Stack>
    </Row>
    <Field label="عنوان التسليم" value={dropoffAddress} maxLength={240} disabled={busy} onChangeText={setDropoffAddress}/>
    <Row gap="sm" flexWrap="wrap">
     <Stack flex={1}>
      <Field label="المسافة بالمتر" value={distanceMeters} disabled={busy} onChangeText={setDistanceMeters} placeholder="2500"/>
     </Stack>
     <Stack flex={1}>
      <Field label="خط العرض للتسليم (اختياري)" value={dropoffLat} disabled={busy} onChangeText={setDropoffLat} placeholder="15.322"/>
     </Stack>
     <Stack flex={1}>
      <Field label="خط الطول للتسليم (اختياري)" value={dropoffLng} disabled={busy} onChangeText={setDropoffLng} placeholder="44.191"/>
     </Stack>
    </Row>
    <Button variant="primary" disabled={busy} onPress={()=>void handleQuote()}>
     طلب تسعيرة التوصيل
    </Button>
   </Stack>
  </Card>
 );
}
