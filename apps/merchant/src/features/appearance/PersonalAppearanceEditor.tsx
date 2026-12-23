import {useEffect,useRef,useState} from 'react';
import {ServiceError,type PersonalAppearance,type Session,type productClient} from '@bthwani/api-client';
import {validApplicationAccent} from '@bthwani/design-tokens';
import {Banner,Body,Button,Card,Field,ItemTitle,Row,Stack} from '@bthwani/ui-expo/components';
import {DesignPreview,useDesignAppearance} from '@bthwani/ui-expo/theme';
import {AccentPresets} from './AccentPresets';

export function PersonalAppearanceEditor({client,session,onBusyChange}:{client:ReturnType<typeof productClient>;session:Session;onBusyChange?:(busy:boolean)=>void}){
 const {setPersonalAccent}=useDesignAppearance();
 const [data,setData]=useState<PersonalAppearance>();
 const [accent,setAccent]=useState('');
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [needsReload,setNeedsReload]=useState(false);
 const [reload,setReload]=useState(0);
 const generation=useRef(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: reload retries the personal appearance read.
 useEffect(()=>{
  let live=true;generation.current++;setData(undefined);setMessage('');
  void client.personalAppearance(session).then(v=>{
   if(live){setData(v);setAccent(v.accent??v.effectiveAccent);setPersonalAccent(v.accent);setNeedsReload(false)}
  },()=>{if(live){setPersonalAccent(null);setMessage('تعذر تحميل مظهر التطبيق.')}});
  return ()=>{live=false;generation.current++};
 },[client,session,setPersonalAccent,reload]);
 async function change(value:string|null){
  if(!data||busy||needsReload)return;
  const current=generation.current;setBusy(true);onBusyChange?.(true);setMessage('');
  try{
   const next=await client.changePersonalAppearance(session,data.revision,value);
   if(current!==generation.current)return;
   setData(next);setAccent(next.accent??next.effectiveAccent);setPersonalAccent(next.accent);setMessage('حُفظ مظهر تطبيقك.');
  }catch(error){if(current!==generation.current)return;setNeedsReload(true);setMessage(error instanceof ServiceError&&error.status===409?'تغير المظهر. أعد التحميل.':'تعذر تأكيد الحفظ. أعد التحميل للتحقق.')}
  finally{onBusyChange?.(false);if(current===generation.current)setBusy(false)}
 }
 return <Card gap="md">
  <ItemTitle>مظهر تطبيق التاجر</ItemTitle>
  {message?<Banner tone="info" role="status">{message}</Banner>:null}
  {data?data.allowed?<>
   <Field label="اللون بصيغة HEX" value={accent} disabled={busy||needsReload} autoCapitalize="characters" onChangeText={v=>setAccent(v.toUpperCase())}/>
   <AccentPresets value={accent} disabled={busy||needsReload} onSelect={setAccent}/>
   {validApplicationAccent(accent)?<DesignPreview accent={accent}><Stack gap="sm" background="canvas" padding="md" radius="card">
    <Body emphasis="strong">معاينة المظهر</Body><Button variant="primary" onPress={()=>{}}>إجراء رئيسي</Button>
   </Stack></DesignPreview>:<Banner tone="warning" role="alert">أدخل لونًا بصيغة HEX صحيحة.</Banner>}
   <Row gap="sm" flexWrap="wrap">
    <Button variant="primary" disabled={busy||needsReload||!validApplicationAccent(accent)} onPress={()=>void change(accent)}>حفظ اللون</Button>
    <Button disabled={busy||needsReload||!data.accent} onPress={()=>void change(null)}>استخدام مظهر المشغل</Button>
   </Row>
  </>:<Body color="muted">التخصيص الشخصي غير متاح حالياً.</Body>:null}
  <Button variant="ghost" disabled={busy} onPress={()=>setReload(n=>n+1)}>إعادة التحميل</Button>
 </Card>;
}
