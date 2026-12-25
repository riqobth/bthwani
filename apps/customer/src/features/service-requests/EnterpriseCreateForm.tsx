import {useRef,useState} from 'react';
import type {Session} from '@bthwani/api-client';
import type {Client} from '@bthwani/ui-expo/delivery-board';
import {Banner,Body,Button,EmptyState,Field,ItemTitle,Row,Stack} from '@bthwani/ui-expo/components';
import {LocationPinPicker} from '../addresses/LocationPinPicker';
import {savedAddressPin,useServiceAddresses} from '../addresses/ServiceAddressChoices';
import {serviceLocations,validServiceText} from './enterprise-request-state';
import type {EnterpriseDraft,EnterprisePolicy,EnterprisePolicyPage} from './enterprise-types';

export function EnterpriseCreateForm({client,session,policies,initialDraft,busy,recovering,onSubmit,onBack}:{
 client:Client;session:Session;policies:EnterprisePolicyPage;busy:boolean;recovering:boolean;
 initialDraft?:EnterpriseDraft;
 onSubmit:(draft:EnterpriseDraft)=>void;onBack:()=>void;
}){
 const [policy,setPolicy]=useState<EnterprisePolicy|undefined>(initialDraft?undefined:policies.items[0]);
 const [policyPage,setPolicyPage]=useState<EnterprisePolicyPage>();
 const [after,setAfter]=useState<string>();
 const [history,setHistory]=useState<(string|undefined)[]>([]);
 const [pageError,setPageError]=useState(false);
 const [loadingPage,setLoadingPage]=useState(false);
 const loading=useRef(false);
 const page=after===undefined?policies:policyPage;
 const [description,setDescription]=useState(initialDraft?.description??'');
 const [include,setInclude]=useState(!!initialDraft?.pickupAddress);
 const [pickup,setPickup]=useState(initialDraft?.pickupAddress??'');
 const [pLat,setPLat]=useState(String(initialDraft?.pickupLatitude??''));
 const [pLng,setPLng]=useState(String(initialDraft?.pickupLongitude??''));
 const [dropoff,setDropoff]=useState(initialDraft?.dropoffAddress??'');
 const [dLat,setDLat]=useState(String(initialDraft?.dropoffLatitude??''));
 const [dLng,setDLng]=useState(String(initialDraft?.dropoffLongitude??''));
 const {addresses}=useServiceAddresses(client,session);
 const locations=!!policy?.requiresLocations||include;
 const pins=serviceLocations(!!policy?.requiresLocations,
  locations?pickup:'',locations?pLat:'',locations?pLng:'',
  locations?dropoff:'',locations?dLat:'',locations?dLng:'');
 const valid=!!policy&&validServiceText(description.trim(),1000)&&pins!==null;
 async function navigate(cursor:string|undefined,previous:(string|undefined)[]){
  if(loading.current)return;
  loading.current=true;setLoadingPage(true);setPageError(false);
  try{
   const result=cursor===undefined?undefined:await client.customerServicePolicies(session,cursor);
   setPolicyPage(result);setAfter(cursor);setHistory(previous);
  }catch{setPageError(true)}
  finally{loading.current=false;setLoadingPage(false)}
 }
 function changePickup(value:string){setPickup(value);setPLat('');setPLng('')}
 function changeDropoff(value:string){setDropoff(value);setDLat('');setDLng('')}
 return <Stack gap="md">
  <Row gap="sm" alignItems="center" flexWrap="wrap">
   <ItemTitle>طلب خدمة مؤسسية</ItemTitle>
   <Button compact variant="ghost" disabled={busy||recovering} onPress={onBack}>العودة إلى الطلبات</Button>
  </Row>
  {recovering?<Banner tone="warning">أعد إدخال بيانات الطلب الأصلي لإعادة المحاولة بالمعرّف نفسه.</Banner>:null}
  {!page?.items.length&&!policy?<EmptyState title="لا توجد خدمات متاحة حاليًا." description="تظهر الخدمات بعد اعتماد سياسة نشطة."/>:<>
   <Body emphasis="strong">اختر الخدمة</Body>
   <Row gap="xs" flexWrap="wrap">{page?.items.map(p=><Button key={p.code} compact
    selected={p.code===policy?.code&&p.revision===policy.revision}
    variant={p.code===policy?.code&&p.revision===policy.revision?'tonal':'secondary'} disabled={busy||loadingPage}
    onPress={()=>setPolicy(p)}>{p.name}</Button>)}</Row>
   {page?.more||history.length?<Row gap="xs" flexWrap="wrap">
    {history.length?<Button compact disabled={busy||loadingPage} onPress={()=>
     void navigate(history.at(-1),history.slice(0,-1))}>الخدمات السابقة</Button>:null}
    {page?.more?<Button compact disabled={busy||loadingPage} onPress={()=>{
     const last=page.items.at(-1);
     if(last)void navigate(last.code,[...history,after]);
    }}>الخدمات التالية</Button>:null}
   </Row>:null}
   {pageError?<Banner tone="warning">تعذّر تحميل صفحة الخدمات. أعد المحاولة، وستبقى المسودة محفوظة في النموذج.</Banner>:null}
   {policy?<Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="md" gap="xs">
    <Body emphasis="strong">{`الخدمة المختارة · ${policy.name}`}</Body>
    <Body>{`العرض · ${policy.quoteTerms}`}</Body>
    <Body>{`الإلغاء · ${policy.cancellationTerms}`}</Body>
    <Body color="muted">{policy.requiredDocumentKinds.length
     ?`المستندات المطلوبة بعد إنشاء الطلب · ${policy.requiredDocumentKinds.join('، ')}`
     :'لا توجد مستندات مطلوبة.'}</Body>
   </Stack>:null}
   <Field label="وصف الخدمة المطلوبة" value={description} onChangeText={setDescription}
    maxLength={1000} disabled={busy}/>
   {!policy?.requiresLocations?<Button variant="secondary" disabled={busy} onPress={()=>{
    setInclude(!include);
    if(include){changePickup('');changeDropoff('')}
   }}>{include?'إخفاء المواقع':'إضافة مواقع الاستلام والتسليم'}</Button>:null}
   {locations?(['pickup','dropoff'] as const).map(kind=>{
    const isPickup=kind==='pickup',title=isPickup?'الاستلام':'التسليم';
    const address=isPickup?pickup:dropoff,lat=isPickup?pLat:dLat,lng=isPickup?pLng:dLng;
    return <Stack key={kind} gap="sm">
     <Body emphasis="strong">{`موقع ${title}`}</Body>
     {addresses.some(a=>savedAddressPin(a)[0]!=='')?<Row gap="xs" flexWrap="wrap">
      {addresses.filter(a=>savedAddressPin(a)[0]!=='').map(a=><Button key={a.id} compact
       disabled={busy} variant="secondary" onPress={()=>{
        const [lat,lng]=savedAddressPin(a);
        if(isPickup){setPickup(a.address);setPLat(lat);setPLng(lng)}
        else{setDropoff(a.address);setDLat(lat);setDLng(lng)}
       }}>{`${a.label} · ${a.address}`}</Button>)}
     </Row>:null}
     <Field label={`عنوان ${title}`} value={address} maxLength={240} disabled={busy}
      onChangeText={isPickup?changePickup:changeDropoff}/>
     <LocationPinPicker label={`تحديد نقطة ${title}`} locationKey={address}
      latitudeLabel={`خط عرض ${title}`} longitudeLabel={`خط طول ${title}`} latitude={lat} longitude={lng}
      disabled={busy} onSelect={(a,b)=>{if(isPickup){setPLat(a);setPLng(b)}else{setDLat(a);setDLng(b)}}}/>
    </Stack>;
   }):null}
   {locations&&pins===null?<Banner tone="warning">أكمل العنوان ونقطة الموقع لكل من الاستلام والتسليم.</Banner>:null}
   <Button variant="primary" disabled={busy||loadingPage||!valid} onPress={()=>{
    if(policy&&pins&&valid)onSubmit({policyCode:policy.code,policyRevision:policy.revision,description:description.trim(),...pins});
   }}>{recovering?'إعادة إرسال الطلب نفسه':'إرسال طلب الخدمة'}</Button>
  </>}
 </Stack>;
}
