import {useEffect,useState} from 'react';
import {defaultStoreAppearance,ServiceError,validStoreAppearance,type Session,type StoreAppearance,type StoreAppearanceState,type productClient} from '@bthwani/api-client';
import {Body,Button,Field,ItemTitle,Row,Stack} from '@bthwani/ui-expo/components';
import {StoreHeader} from '@bthwani/ui-expo/store-header';
import {AccentPresets} from '../appearance/AccentPresets';

export function StoreAppearanceEditor({client,session,id,name}:{client:ReturnType<typeof productClient>;session:Session;id:number;name:string}){
 const [data,setData]=useState<StoreAppearanceState>();
 const [draft,setDraft]=useState<StoreAppearance>(defaultStoreAppearance);
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [refresh,setRefresh]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: refresh explicitly retries the appearance read.
 useEffect(()=>{
  let live=true;setData(undefined);setMessage('');
  void client.storeAppearance(session,id).then(v=>{if(live){setData(v);setDraft(v.draft)}},()=>{if(live)setMessage('تعذر تحميل المظهر.')});
  return ()=>{live=false};
 },[client,session,id,refresh]);
 async function change(command:'save'|'submit'){
  if(!data||busy||command==='save'&&!validStoreAppearance(draft))return;
  setBusy(true);setMessage('');
  try{
   const next=await client.changeStoreAppearance(session,id,{revision:data.revision,command,...(command==='save'?{value:draft}:{})});
   setData(next);setDraft(next.draft);setMessage(command==='save'?'حُفظت المسودة.':'أُرسلت للمراجعة.');
  }catch(error){setMessage(error instanceof ServiceError&&error.status===409?'تغيرت المسودة. أعد التحميل قبل المحاولة.':'تعذر تأكيد العملية. أعد التحميل للتحقق.')}
  finally{setBusy(false)}
 }
 const dirty=data!==undefined&&JSON.stringify(draft)!==JSON.stringify(data.draft);
 return <Stack gap="md" padding="lg" radius="card" background="surface">
  <ItemTitle>مظهر المتجر</ItemTitle>
  <Body color="muted">خصص قالب واجهة متجرك ولونه. تُراجع التغييرات قبل نشرها.</Body>
  {message?<Body role="status">{message}</Body>:null}
  {!data?<Body>جارٍ تحميل المظهر أو تعذر تحميله.</Body>:<>
   <Body>الحالة {data.state==='submitted'?'قيد المراجعة':data.state==='published'?'منشور':'مسودة'}</Body>
   {data.state==='published'&&data.publishedRevision===null?<Body color="muted">طُبق مظهر جميع المتاجر. يمكنك إرسال مظهر متجرك للمراجعة مجدداً.</Body>:null}
   <Row gap="sm" flexWrap="wrap">{(['classic','featured'] as const).map(template=><Button key={template} selected={draft.template===template}
    variant={draft.template===template?'tonal':'secondary'} disabled={busy} onPress={()=>setDraft({...draft,template})}>{template==='classic'?'تقليدي':'بارز'}</Button>)}</Row>
   <Field label="اللون بصيغة HEX" value={draft.accent} disabled={busy} autoCapitalize="characters" onChangeText={accent=>setDraft({...draft,accent:accent.toUpperCase()})}/>
   <AccentPresets value={draft.accent} disabled={busy} onSelect={accent=>setDraft({...draft,accent})}/>
   {validStoreAppearance(draft)?<><Body>معاينة رأس المتجر</Body><StoreHeader name={name} subtitle="واجهة المتجر" appearance={draft}/></>:<Body color="danger">اختر لوناً داكناً بتباين كافٍ مع الأبيض.</Body>}
   <Button disabled={busy||!validStoreAppearance(draft)} variant="primary" onPress={()=>void change('save')}>حفظ المسودة</Button>
   <Button disabled={busy||data.state!=='draft'||dirty||data.revision==='0'} onPress={()=>void change('submit')}>إرسال للمراجعة</Button>
   {data.state==='draft'&&dirty?<Body color="muted">احفظ المسودة أولًا قبل الإرسال للمراجعة.</Body>:null}
  </>}
  <Button disabled={busy} variant="ghost" onPress={()=>setRefresh(n=>n+1)}>إعادة التحميل</Button>
 </Stack>;
}
