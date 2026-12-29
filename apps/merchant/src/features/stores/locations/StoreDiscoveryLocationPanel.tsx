import {useEffect,useRef,useState} from 'react';
import {parseCoordinatePairInput,ServiceError,type Session,type StoreDiscoveryLocation,type productClient} from '@bthwani/api-client';
import {Body,Button,Card,Row,SectionTitle,Stack} from '@bthwani/ui/components';
import {LocationPinPicker} from '@bthwani/ui/location-pin-picker';
import {DevicePositionButton} from '@bthwani/ui/device-position';

export function StoreDiscoveryLocationPanel({client,session,storeId,busy}:{client:ReturnType<typeof productClient>;session:Session;storeId:number;busy:boolean}){
 const [current,setCurrent]=useState<StoreDiscoveryLocation|null>(null);
 const [latitude,setLatitude]=useState(''),[longitude,setLongitude]=useState('');
 const [confirm,setConfirm]=useState<'publish'|'clear'|null>(null);
 const [working,setWorking]=useState(false),[message,setMessage]=useState('');
 const generation=useRef(0),writing=useRef(false);
 function apply(value:StoreDiscoveryLocation){
  setCurrent(value);setLatitude(value.latitude===null?'':String(value.latitude));
  setLongitude(value.longitude===null?'':String(value.longitude));setConfirm(null);
 }
 async function load(notice=''){
  const n=++generation.current;
  setWorking(true);setCurrent(null);setConfirm(null);setMessage(notice);
  try{
   const value=await client.storeDiscoveryLocation(session,storeId);
   if(n===generation.current)apply(value);
  }catch{
   if(n===generation.current)setMessage('تعذّر تحميل موقع المتجر. أعد المحاولة للتحقق من الحالة المنشورة.');
  }finally{if(n===generation.current)setWorking(false)}
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: reload when the authorized Store or session changes.
 useEffect(()=>{void load();return ()=>{generation.current++}},[client,session,storeId]);
 const pair=parseCoordinatePairInput(latitude,longitude);
 const valid=pair!=='invalid'&&pair.lat!==null&&pair.lng!==null;
 const locked=busy||working||!current;
 function change(lat:string,lon:string){setLatitude(lat);setLongitude(lon);setConfirm(null);setMessage('')}
 async function save(){
  if(!current||!confirm||writing.current||locked)return;
  if(confirm==='publish'&&!valid)return;
  const intent={profileRevision:current.profileRevision,revision:current.revision,
   latitude:confirm==='publish'&&pair!=='invalid'?pair.lat:null,
   longitude:confirm==='publish'&&pair!=='invalid'?pair.lng:null};
  const n=++generation.current;
  writing.current=true;setWorking(true);setMessage('');
  try{
   const value=await client.setStoreDiscoveryLocation(session,storeId,intent);
   if(n===generation.current){
    apply(value);
    const pending=value.pendingLatitude!=null&&value.pendingLongitude!=null&&
     value.pendingLatitude===intent.latitude&&value.pendingLongitude===intent.longitude;
    setMessage(pending?'أُرسل طلب تعديل الموقع وبانتظار موافقة المشغل. يبقى الموقع المنشور الحالي فعّالًا حتى الاعتماد.':
     value.latitude===null?'أُزيل الموقع المنشور.':'نُشر موقع المتجر للعامة.');
   }
  }catch(error){
   if(n!==generation.current)return;
   try{
    const value=await client.storeDiscoveryLocation(session,storeId);
    if(n!==generation.current)return;
    apply(value);
    const published=value.latitude===intent.latitude&&value.longitude===intent.longitude&&
     (intent.latitude!==null||value.pendingLatitude==null&&value.pendingLongitude==null);
    const pending=intent.latitude!==null&&value.pendingLatitude===intent.latitude&&value.pendingLongitude===intent.longitude;
    const matches=value.profileRevision===intent.profileRevision&&BigInt(value.revision)>=BigInt(intent.revision)&&
     (published||pending);
    setMessage(matches?(pending?'تم التحقق من طلب التعديل المعلّق.':'تم التحقق من الحالة المنشورة.'):error instanceof ServiceError&&error.status===409?
     'تغيّرت بيانات المتجر أو الموقع. راجع الحالة قبل النشر.':'لم يتأكد التغيير. راجع الحالة الحالية قبل المحاولة.');
   }catch{
    if(n===generation.current){setCurrent(null);setConfirm(null);setMessage('لم تتأكد نتيجة الحفظ. أعد التحميل للتحقق قبل أي تعديل.')}
   }
  }finally{
   writing.current=false;
   if(n===generation.current)setWorking(false);
  }
 }
 return <Card gap="sm">
  <SectionTitle>موقع المتجر في الاكتشاف</SectionTitle>
  <Body color="muted">يمكن نشر نقطة عنوان المتجر للعامة في صفحته المباشرة والسوق. يبقى ظهور المتجر في السوق وفهرسته اختيارين مستقلين.</Body>
  {message?<Body role="status" color="muted">{message}</Body>:null}
  {!current?<Button variant="secondary" disabled={busy||working} onPress={()=>void load()}>{working?'جارٍ التحميل…':'إعادة تحميل الموقع'}</Button>:<>
   <Body emphasis="strong">{current.city} · {current.address}</Body>
   <Body color="muted">{current.latitude===null?'لا توجد نقطة منشورة.':`النقطة المنشورة · ${current.latitude}, ${current.longitude}`}</Body>
   {current.pendingLatitude!=null&&current.pendingLongitude!=null?
    <Body role="status" color="warning">{`طلب تعديل معلّق بانتظار موافقة المشغل · ${current.pendingLatitude}, ${current.pendingLongitude}`}</Body>:null}
   <LocationPinPicker label="تحديد موقع المتجر على الخريطة" locationKey={`${storeId}:${current.profileRevision}`}
    latitudeLabel="خط عرض المتجر" longitudeLabel="خط طول المتجر" disabled={locked}
    latitude={latitude} longitude={longitude} onSelect={change}/>
   <DevicePositionButton label="استخدام موقع الجهاز عند المتجر" disabled={locked}
    onLocation={point=>change(point.latitude.toFixed(7),point.longitude.toFixed(7))}/>
   {pair==='invalid'?<Body role="alert" color="warning">أدخل خط عرض وطول صالحين معًا.</Body>:null}
   <Row gap="sm" flexWrap="wrap">
    <Button disabled={locked||!valid} onPress={()=>setConfirm('publish')}>مراجعة نشر الموقع</Button>
    {current.latitude!==null||current.pendingLatitude!=null?<Button variant="secondary" disabled={locked} onPress={()=>setConfirm('clear')}>
     {current.latitude!==null?'إزالة الموقع المنشور':'سحب طلب التعديل'}</Button>:null}
   </Row>
   {confirm?<Stack gap="sm">
    <Body role="alert">{confirm==='publish'?
     `سيظهر الموقع ${latitude}, ${longitude} للعامة لعنوان ${current.city} · ${current.address}. تأكد أنه موقع المتجر العام.`:
     'ستُزال النقطة من العرض العام ويُسحب أي طلب تعديل معلّق.'}</Body>
    <Row gap="sm" flexWrap="wrap">
     <Button variant="primary" disabled={locked} onPress={()=>void save()}>{confirm==='publish'?'تأكيد النشر للعامة':'تأكيد الإزالة'}</Button>
     <Button variant="ghost" disabled={working} onPress={()=>setConfirm(null)}>إلغاء</Button>
    </Row>
   </Stack>:null}
  </>}
 </Card>;
}
