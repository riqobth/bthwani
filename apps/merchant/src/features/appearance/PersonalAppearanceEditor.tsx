import {useEffect,useRef,useState} from 'react';
import {ServiceError,type PersonalAppearance,type Session,type productClient} from '@bthwani/api-client';
import {validApplicationAccent} from '@bthwani/design-tokens';
import {Banner,Body,Button,Card,Field,ItemTitle,Row,Stack} from '@bthwani/ui-expo/components';
import {DesignPreview,useDesignAppearance} from '@bthwani/ui-expo/theme';
import {AccentPresets} from './AccentPresets';

type Candidate={value:string|null};
const sameAccent=(a:string|null,b:string|null)=>a?.toUpperCase()===b?.toUpperCase();

export function PersonalAppearanceEditor({client,session,onBusyChange}:{client:ReturnType<typeof productClient>;session:Session;onBusyChange?:(busy:boolean)=>void}){
 const {setPersonalAccent}=useDesignAppearance();
 const [data,setData]=useState<PersonalAppearance>();
 const [accent,setAccent]=useState('');
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [needsReload,setNeedsReload]=useState(false);
 const [candidate,setCandidate]=useState<Candidate>();
 const generation=useRef(0);
 const inFlight=useRef(false);
 useEffect(()=>{
  let live=true;
  generation.current++;
  inFlight.current=false;
  setData(undefined);setAccent('');setMessage('');setCandidate(undefined);setNeedsReload(false);setBusy(false);
  void client.personalAppearance(session).then(v=>{
   if(live){setData(v);setAccent(v.accent??v.effectiveAccent);setPersonalAccent(v.accent)}
  },()=>{if(live){setPersonalAccent(null);setNeedsReload(true);setMessage('تعذر تحميل مظهر التطبيق. أعد المحاولة.')}});
  return ()=>{live=false;generation.current++};
 },[client,session,setPersonalAccent]);
 async function change(value:string|null){
  if(!data||!data.allowed||inFlight.current||needsReload)return;
  const current=generation.current;
  inFlight.current=true;setBusy(true);onBusyChange?.(true);setMessage('');
  try{
   const next=await client.changePersonalAppearance(session,data.revision,value);
   if(current!==generation.current)return;
   setData(next);setAccent(next.accent??next.effectiveAccent);setPersonalAccent(next.accent);
   setCandidate(undefined);setMessage('حُفظ مظهر تطبيقك.');
  }catch(error){
   if(current!==generation.current)return;
   setCandidate({value});setNeedsReload(true);
   setMessage(error instanceof ServiceError&&error.status===409?'تغير المظهر. أعد التحميل لمراجعة اختيارك.':'تعذر تأكيد الحفظ. أعد التحميل للتحقق من النتيجة.');
  }finally{
   if(current===generation.current){inFlight.current=false;setBusy(false);onBusyChange?.(false)}
  }
 }
 async function reload(){
  if(inFlight.current)return;
  const current=generation.current;
  const pending=candidate??(data&&accent!==(data.accent??data.effectiveAccent)?{value:accent}:undefined);
  inFlight.current=true;setBusy(true);onBusyChange?.(true);setMessage('');
  try{
   const next=await client.personalAppearance(session);
   if(current!==generation.current)return;
   const applied=!!pending&&sameAccent(next.accent,pending.value);
   setData(next);setAccent(next.accent??next.effectiveAccent);setPersonalAccent(next.accent);
   setCandidate(applied?undefined:pending);setNeedsReload(false);
   setMessage(applied?'تم التحقق من حفظ اختيارك.':pending?'حُمّلت الحالة الحالية. يمكنك استعادة اختيارك.':'حُمّل المظهر الحالي.');
  }catch{
   if(current!==generation.current)return;
   setCandidate(pending);setNeedsReload(true);setMessage('تعذر تحميل المظهر. احتفظنا باختيارك، حاول مجددًا.');
  }finally{
   if(current===generation.current){inFlight.current=false;setBusy(false);onBusyChange?.(false)}
  }
 }
 const disabled=busy||needsReload||!!candidate;
 return <Card gap="md">
  <ItemTitle>مظهر تطبيق التاجر</ItemTitle>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {candidate&&!needsReload?<Stack gap="sm">
   <Body>اختيارك السابق {candidate.value??'مظهر المشغل'}</Body>
   {data?.allowed?<Button disabled={busy} onPress={()=>{
    setAccent(candidate.value??data.effectiveAccent);setCandidate(undefined);
    setMessage(candidate.value===null?'يمكنك الآن اختيار مظهر المشغل.':'راجع اللون ثم احفظه.');
   }}>استعادة الاختيار</Button>:null}
   <Button variant="ghost" disabled={busy} onPress={()=>{setCandidate(undefined);setMessage('تم تجاهل الاختيار السابق.')}}>تجاهل الاختيار</Button>
  </Stack>:null}
  {data?data.allowed?<>
   <Field label="اللون بصيغة HEX" value={accent} disabled={disabled} autoCapitalize="characters" onChangeText={v=>setAccent(v.toUpperCase())}/>
   <AccentPresets value={accent} disabled={disabled} onSelect={setAccent}/>
   {validApplicationAccent(accent)?<DesignPreview accent={accent}><Stack gap="sm" background="canvas" padding="md" radius="card">
    <Body emphasis="strong">معاينة المظهر</Body><Button variant="primary" onPress={()=>{}}>إجراء رئيسي</Button>
   </Stack></DesignPreview>:<Banner tone="warning" role="alert">أدخل لونًا بصيغة HEX صحيحة.</Banner>}
   <Row gap="sm" flexWrap="wrap">
    <Button variant="primary" disabled={disabled||!validApplicationAccent(accent)} onPress={()=>void change(accent)}>حفظ اللون</Button>
    <Button disabled={disabled||!data.accent} onPress={()=>void change(null)}>استخدام مظهر المشغل</Button>
   </Row>
  </>:<Body color="muted">التخصيص الشخصي غير متاح حالياً.</Body>:null}
  <Button variant="ghost" disabled={busy} onPress={()=>void reload()}>إعادة التحميل</Button>
 </Card>;
}
