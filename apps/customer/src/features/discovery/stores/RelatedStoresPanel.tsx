import {formatMoney, type Offer, type productClient, type RelatedPublicStore, type Session} from '@bthwani/api-client';
import {Banner, Body, Button, Card, SectionTitle, Stack} from '@bthwani/ui/components';
import {offerDisplayTitle} from '@bthwani/ui/offer-card';
import {useEffect, useState} from 'react';
import {AppState, Platform} from 'react-native';
import {NearbyLocationPicker} from '../locations/NearbyLocationPicker';
import {distanceLabel, stillAuthorizedOrigin, straightLineKm, type NearbyOrigin} from '../locations/nearby-stores';
import {orderableStoreState} from './store-search';

export function RelatedStoresPanel({api,session,scope,storeId,origin,onOrigin,onOpen}:{
 api:ReturnType<typeof productClient>;session?:Session;scope?:string;storeId:number;
 origin:NearbyOrigin|null;onOrigin:(value:NearbyOrigin|null)=>void;onOpen:(id:number)=>void;
}){
 const [rows,setRows]=useState<RelatedPublicStore[]|null>(null);
 const [failed,setFailed]=useState(false);
 const [request,setRequest]=useState({id:storeId});
 const [picker,setPicker]=useState(false);
 const [verified,setVerified]=useState<NearbyOrigin|null>(null);
 const [preview,setPreview]=useState<{id:number;offers:Offer[]|null}|null>(null);
 const [previewAttempt,setPreviewAttempt]=useState(0);
 const [expanded,setExpanded]=useState(false);
 const current=origin&&origin.scope===scope?origin:null;
 useEffect(()=>{
  let live=true,active=true,generation=0;
  let timer:ReturnType<typeof setTimeout>|undefined;
  setRows(null);setFailed(false);
  function cancel(){if(timer!==undefined)clearTimeout(timer);timer=undefined}
  async function load(){
   if(!live||!active)return;
   cancel();const version=++generation;
   try{
    const value=await api.relatedPublicStores(request.id);
    if(live&&active&&version===generation){setRows(value);setFailed(false)}
   }catch{
    if(live&&active&&version===generation){setRows(null);setFailed(true)}
   }finally{
    if(live&&active&&version===generation)timer=setTimeout(()=>void load(),30000);
   }
  }
  function visibility(next:boolean){
   if(active===next)return;
   active=next;generation++;cancel();
   if(next)void load();else setRows(null);
  }
  if(Platform.OS==='web'){
   active=!document.hidden;
   const changed=()=>visibility(!document.hidden);
   const focused=()=>{if(!document.hidden){if(active)void load();else visibility(true)}};
   if(active)void load();
   document.addEventListener('visibilitychange',changed);window.addEventListener('focus',focused);
   return ()=>{live=false;generation++;cancel();document.removeEventListener('visibilitychange',changed);window.removeEventListener('focus',focused)};
  }
  active=AppState.currentState!=='background'&&AppState.currentState!=='inactive';
  if(active)void load();
  const subscription=AppState.addEventListener('change',state=>visibility(state==='active'));
  return ()=>{live=false;generation++;cancel();subscription.remove()};
 },[api,request]);
 useEffect(()=>{
  let live=true;
  if(!current?.address||!scope||!session){setVerified(current?.address?null:current);return;}
  const verify=()=>{
   setVerified(null);
   void api.customerAddresses(session).then(addresses=>{
    if(!live)return;
    if(stillAuthorizedOrigin(current,addresses,scope))setVerified(current);else onOrigin(null);
   },()=>{if(live)onOrigin(null)});
  };
  verify();
  const subscription=AppState.addEventListener('change',state=>{if(state==='active')verify()});
  return ()=>{live=false;subscription.remove()};
 },[api,session,scope,current,onOrigin]);
 const point=verified===current?current?.point:null;
 const members=rows?.filter(row=>row.id!==storeId)??[];
 const ranked=point?(rows??[]).flatMap(row=>row.location&&orderableStoreState(row)&&(row.pickupEnabled||
   (row.deliveryEnabled&&verified?.address&&row.serviceAreaIds.includes(verified.address.serviceAreaId)))?
   [{row,km:straightLineKm(point,row.location)}]:[]).filter(item=>Number.isFinite(item.km))
  .sort((a,b)=>a.km-b.km||a.row.id-b.row.id):[];
 const nearest=ranked[0];
 const nearestId=nearest?.row.id;
 // biome-ignore lint/correctness/useExhaustiveDependencies: refresh prices after each relationship refresh and explicit retry.
 useEffect(()=>{
  let live=true;
  setPreview(null);
  if(nearestId!==undefined){
   void api.shop(nearestId,true).then(
    result=>{if(live)setPreview({id:nearestId,offers:result.offers.slice(0,3)})},
    ()=>{if(live)setPreview({id:nearestId,offers:null})});
  }
  return ()=>{live=false};
 },[api,nearestId,rows,previewAttempt]);
 const currentPreview=preview?.id===nearestId?preview:null;
 if(!failed&&(!rows||!members.length))return null;
 return <Card padding="sm" gap="xs">
  <Button compact variant="ghost" expanded={expanded} onPress={()=>setExpanded(value=>!value)}>
   {expanded?'إخفاء المتاجر المرتبطة':'متاجر مرتبطة · عرض الاقتراحات'}
  </Button>
  {expanded&&failed?<Stack gap="sm">
   <Banner tone="warning" role="alert">تعذر تحميل المتاجر المرتبطة.</Banner>
   <Button onPress={()=>setRequest({id:storeId})}>إعادة المحاولة</Button>
  </Stack>:expanded?<>
   <Body color="muted">لكل متجر عروضه وأسعاره الحالية. اختر متجرًا لمراجعة عروضه.</Body>
   {nearest?<Body emphasis="strong">الأقرب المتاح للطلب حاليًا · {nearest.row.name} · {distanceLabel(nearest.km)}</Body>:null}
   {nearestId!==undefined?<Stack gap="xs">
    <SectionTitle>أسعار المتجر المقترح</SectionTitle>
    <Body color="muted">أمثلة من العروض المنشورة حاليًا</Body>
    {!currentPreview?<Body role="status" color="muted">جارٍ تحميل الأسعار…</Body>:
     currentPreview.offers===null?<Stack gap="xs">
      <Body role="alert" color="warning">تعذر تحميل أسعار المتجر.</Body>
      <Button variant="secondary" onPress={()=>setPreviewAttempt(n=>n+1)}>إعادة تحميل الأسعار</Button>
     </Stack>:currentPreview.offers.length===0?<Body color="muted">لا توجد عروض منشورة حاليًا.</Body>:
      currentPreview.offers.map(offer=><Body key={offer.id}>{offerDisplayTitle(offer)} · {offer.unit} · {formatMoney(offer.priceMinor,offer.currency)}</Body>)}
    {nearestId!==storeId?<Button variant="secondary" onPress={()=>onOpen(nearestId)}>عرض جميع عروض المتجر المقترح</Button>:null}
   </Stack>:null}
   {point&&!nearest?<Body color="muted">تعذر تأكيد أهلية متجر لهذا الموقع. اختر عنوانًا محفوظًا للتحقق من منطقة التوصيل.</Body>:null}
   <Button variant="secondary" onPress={()=>setPicker(true)}>{current?'تغيير موقع الاقتراح':'اختيار موقع لاقتراح الأقرب'}</Button>
   {(rows??[]).map(row=><Stack key={row.id} gap="xs">
    <Body>{row.name} · {row.city}{row.id===storeId?' · المتجر الحالي':''}</Body>
    {point&&row.location?<Body color="muted">{distanceLabel(straightLineKm(point,row.location))}</Body>:null}
    {!orderableStoreState(row)?<Body color="muted">الطلبات غير متاحة حاليًا</Body>:null}
    {row.id!==storeId&&row.id!==nearestId?<Button variant="ghost" onPress={()=>onOpen(row.id)}>فتح المتجر</Button>:null}
   </Stack>)}
  </>:null}
  {picker?<NearbyLocationPicker api={api} session={session} scope={scope} origin={current}
   onSelect={value=>{onOrigin(value);setPicker(false)}} onStale={()=>onOrigin(null)} onClose={()=>setPicker(false)}/>:null}
 </Card>;
}
