import {useEffect,useState} from 'react';
import {Platform,ScrollView} from 'react-native';
import {productClient,type PublicDeliveryTracking,ServiceError} from '@bthwani/api-client';
import {Body,Button,PageTitle,Stack} from '@bthwani/ui/components';
import {useProductDateTime} from '@bthwani/ui/date-time';

export function isPublicDeliveryTrackingPage(){
 return Platform.OS==='web'&&typeof window!=='undefined'&&new URLSearchParams(window.location.search).get('tracking')==='1';
}
const labels={assigned:'أُسند التوصيل',in_transit:'الطلب في الطريق',delivered:'تم التوصيل'} as const;
export function PublicDeliveryTrackingPage(){
 const formatDate=useProductDateTime();
 const [client]=useState(()=>typeof window!=='undefined'?productClient(window.location.origin,window.location.origin,'browser'):undefined);
 const [result,setResult]=useState<PublicDeliveryTracking>();
 const [status,setStatus]=useState('جارٍ تحميل حالة التوصيل…');
 const [attempt,setAttempt]=useState(0);
 useEffect(()=>{
  const changed=()=>setAttempt(n=>n+1);
  window.addEventListener('hashchange',changed);
  return ()=>window.removeEventListener('hashchange',changed);
 },[]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: A manual refresh repeats the current read.
 useEffect(()=>{
  let live=true,timer:ReturnType<typeof setTimeout>|undefined,expiry:ReturnType<typeof setTimeout>|undefined;
  async function load(){
   try{
    const token=typeof window!=='undefined'?window.location.hash.slice(1):'';
    if(!client)throw new ServiceError(404);
    const data=await client.publicDeliveryTracking(token);
    if(!live)return;
    setResult(data);setStatus('');
    if(expiry!==undefined)clearTimeout(expiry);
    expiry=setTimeout(()=>{
     setResult(undefined);setStatus('انتهت صلاحية الرابط. اطلب رابطًا جديدًا من صاحب الطلب.');
    },Math.max(0,Date.parse(data.expiresAt)-Date.now()));
    timer=setTimeout(()=>void load(),15000);
   }catch(e){
    if(!live)return;
    setResult(undefined);
    const expired=e instanceof ServiceError&&[400,404,403].includes(e.status);
    setStatus(expired?'الرابط غير صالح أو انتهت صلاحيته أو أُلغي. اطلب رابطًا جديدًا من صاحب الطلب.':
     'تعذّر تحديث حالة التوصيل. أعد المحاولة.');
   }
  }
  setResult(undefined);setStatus('جارٍ تحميل حالة التوصيل…');void load();
  return ()=>{live=false;if(timer!==undefined)clearTimeout(timer);if(expiry!==undefined)clearTimeout(expiry)};
 },[client,attempt]);
 return <ScrollView><Stack padding="lg" gap="md">
  <PageTitle>حالة التوصيل المشتركة</PageTitle>
  {result?<><Body emphasis="strong">{labels[result.stage]}</Body><Body color="muted">الرابط صالح حتى {formatDate(result.expiresAt)}</Body></>:
   <Body role="status">{status}</Body>}
  <Button variant="secondary" onPress={()=>setAttempt(n=>n+1)}>تحديث الحالة</Button>
 </Stack></ScrollView>;
}
