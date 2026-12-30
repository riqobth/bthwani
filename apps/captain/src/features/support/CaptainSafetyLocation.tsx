import {useEffect,useRef,useState} from 'react';
import {AppState,Platform,Share,Text} from 'react-native';
import {DevicePositionButton} from '@bthwani/ui/device-position';
import {type DevicePositionSnapshot} from '@bthwani/ui/device-position-types';
import {localSimulation} from '@bthwani/ui/local-simulation';
import {Body,Button,Stack} from '@bthwani/ui/components';
import {useDesignTheme} from '@bthwani/ui/theme';
import {captainSafetyLocationLink} from './captain-safety-location';

export function CaptainSafetyLocation(){
 const theme=useDesignTheme();
 const [snapshot,setSnapshot]=useState<DevicePositionSnapshot>();
 const [generation,setGeneration]=useState(0);
 const [message,setMessage]=useState('');
 const lifecycle=useRef(0);
 const mounted=useRef(true);
 const visible=useRef(AppState.currentState!=='background');
 useEffect(()=>{
  mounted.current=true;
  function clear(){
   lifecycle.current++;
   setSnapshot(undefined);setMessage('');setGeneration(v=>v+1);
  }
  const sub=AppState.addEventListener('change',state=>{
   if(state==='background'){visible.current=false;clear();}
   else if(state==='active')visible.current=true;
  });
  const onVisibility=()=>{
   if(document.visibilityState==='hidden'){visible.current=false;clear();}
   else visible.current=true;
  };
  if(Platform.OS==='web'&&typeof document!=='undefined')document.addEventListener('visibilitychange',onVisibility);
  return ()=>{
   mounted.current=false;lifecycle.current++;sub.remove();
   if(Platform.OS==='web'&&typeof document!=='undefined')document.removeEventListener('visibilitychange',onVisibility);
  };
 },[]);
 useEffect(()=>{
  if(!snapshot)return;
  const remaining=Math.max(0,snapshot.timestamp+60000-Date.now());
  const timer=setTimeout(()=>{
   setSnapshot(undefined);setMessage('انتهت صلاحية الموقع. حدده مجددًا قبل المشاركة.');
  },remaining+1);
  return ()=>clearTimeout(timer);
 },[snapshot]);
 const link=snapshot?captainSafetyLocationLink(snapshot,Date.now()):undefined;
 function currentLink(){
  const value=snapshot?captainSafetyLocationLink(snapshot,Date.now()):undefined;
  if(!visible.current||!value){
   setSnapshot(undefined);setMessage('حدد موقعًا حديثًا قبل المشاركة.');return undefined;
  }
  return value;
 }
 async function share(){
  const value=currentLink();if(!value)return;
  const revision=lifecycle.current;
  try{
   if(Platform.OS!=='web'){
    const result=await Share.share({message:value});
    if(result.action===Share.dismissedAction)return;
   }
   else if(typeof navigator!=='undefined'&&navigator.share)await navigator.share({url:value});
   else {setMessage('حدد الرابط الظاهر لنسخه يدويًا.');return;}
   if(mounted.current&&revision===lifecycle.current)setMessage('أُغلقت نافذة المشاركة. تحقق من الإرسال لدى المستلم.');
  }catch(error){
   if(mounted.current&&revision===lifecycle.current&&!(error instanceof Error&&error.name==='AbortError'))
    setMessage('تعذّرت المشاركة. يمكنك نسخ الرابط الظاهر يدويًا.');
  }
 }
 async function copy(){
  const value=currentLink();if(!value)return;
  const revision=lifecycle.current;
  try{
   if(Platform.OS!=='web'||typeof navigator==='undefined'||!navigator.clipboard)throw new Error('unavailable');
   await navigator.clipboard.writeText(value);
   if(mounted.current&&revision===lifecycle.current)setMessage('نُسخ رابط الموقع.');
  }catch{
   if(mounted.current&&revision===lifecycle.current)setMessage('حدد الرابط الظاهر لنسخه يدويًا.');
  }
 }
 const webShare=Platform.OS==='web'&&typeof navigator!=='undefined'&&typeof navigator.share==='function';
 return <Stack gap="sm">
  <Body emphasis="strong">مشاركة موقعك للسلامة</Body>
  <Body color="muted">حدد موقعك الحالي وراجعه قبل إرساله لشخص موثوق. المشاركة اختيارية ولمرة واحدة.</Body>
  <DevicePositionButton key={generation} label="تحديد موقعك للمشاركة" onLocation={(_point,value)=>{
   if(visible.current){setSnapshot(value);setMessage('');}
  }}/>
  {snapshot&&link?<>
   <Body>سيظهر الموقع الدقيق في الرابط. فتحه يرسل الإحداثيات إلى OpenStreetMap.</Body>
   {snapshot.accuracy!==null?<Body color="muted">{`دقة الجهاز التقريبية: ${Math.round(snapshot.accuracy)} متر`}</Body>:null}
   <Text selectable style={{color:theme.text}}>{link}</Text>
   {Platform.OS!=='web'||webShare?<Button onPress={()=>void share()}>تأكيد ومشاركة الموقع</Button>:null}
   {Platform.OS==='web'?<Button variant="secondary" onPress={()=>void copy()}>نسخ رابط الموقع</Button>:null}
   <Button variant="ghost" onPress={()=>{setSnapshot(undefined);setMessage('')}}>إلغاء معاينة الموقع</Button>
  </>:null}
  {message?<Body role="status" color="muted">{message}</Body>:null}
  {localSimulation?<Body color="muted">يستخدم التطوير المحلي موقعًا تجريبيًا.</Body>:null}
 </Stack>;
}
