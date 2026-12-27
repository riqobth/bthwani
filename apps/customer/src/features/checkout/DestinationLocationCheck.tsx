import {useEffect,useRef,useState} from 'react';
import {Body,Button,Stack} from '@bthwani/ui-expo/components';
import {getDeviceLocation} from './device-location';
import {assessDestinationLocation,type DestinationAssessment,type DestinationPoint} from './destination-distance';
import {localSimulation} from '@bthwani/ui-expo/local-simulation';

type CheckState=Extract<DestinationAssessment,{meters:number}>|{kind:'confirmed';meters:number};

export function DestinationLocationCheck({point,disabled,onReview,onEdit}:{
 point:DestinationPoint;disabled:boolean;onReview:(required:boolean)=>void;onEdit:()=>void;
}) {
 const [state,setState]=useState<CheckState>();
 const [failure,setFailure]=useState<'denied'|'unavailable'>();
 const [busy,setBusy]=useState(false);
 const active=useRef(true);
 const running=useRef(false);
 useEffect(()=>{active.current=true;return ()=>{active.current=false}},[]);
 async function compare(){
  if(disabled||running.current)return;
  running.current=true;
  setBusy(true);
  setFailure(undefined);
  try{
   const result=await getDeviceLocation();
   if(!active.current)return;
   const assessment=assessDestinationLocation(result,point);
   if(!('meters' in assessment)){
    setFailure(assessment.kind);
    return;
   }
   setState(assessment);
   onReview(assessment.kind==='far');
  }catch{
   if(active.current)setFailure('unavailable');
  }finally{
   running.current=false;
   if(active.current)setBusy(false);
  }
 }
 const distance=state&&'meters' in state?new Intl.NumberFormat('ar',{maximumFractionDigits:1}).format(state.meters/1000):null;
 return <Stack gap="xs" testID="checkout-location-check">
  <Body color="muted">{localSimulation?'تُقارن الوجهة بنقطة تجريبية.':'يمكنك مقارنة دبوس التوصيل بموقع جهازك. يُستخدم موقع الجهاز للمقارنة فقط.'}</Body>
  <Button compact variant="secondary" disabled={disabled||busy} onPress={()=>void compare()}>
   {busy?'جارٍ تحديد الموقع…':localSimulation?'مقارنة العنوان بالموقع التجريبي':'مقارنة العنوان بموقعي'}
  </Button>
  {failure==='denied'?<Body role="status" color="muted">لم يُسمح باستخدام الموقع. يمكنك إعادة المحاولة.</Body>:
   failure==='unavailable'?<Body role="status" color="muted">تعذّرت مقارنة الموقع بدقة كافية. يمكنك إعادة المحاولة.</Body>:null}
  {state?.kind==='near'?<Body role="status" color="muted">{localSimulation?'العنوان قريب من الموقع التجريبي.':'العنوان قريب من موقع جهازك.'}</Body>:
   state?.kind==='far'?<Stack gap="xs">
    <Body role="alert" color="warning">{localSimulation?'الموقع التجريبي مختلف عن عنوان التوصيل.':'موقعك مختلف عن عنوان التوصيل.'} المسافة التقريبية بينهما {distance} كم. تحقق من أن هذا هو عنوان المستلم المقصود.</Body>
    <Button variant="secondary" disabled={disabled} onPress={onEdit}>تغيير العنوان أو دبوسه</Button>
    <Button variant="secondary" disabled={disabled||busy} onPress={()=>{setState({...state,kind:'confirmed'});onReview(false)}}>
     متابعة بالعنوان المحدد
    </Button>
   </Stack>:state?.kind==='confirmed'?<Body role="status" color="success">تم تأكيد عنوان المستلم المحدد.</Body>:null}
 </Stack>;
}
