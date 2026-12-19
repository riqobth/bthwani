import {useEffect,useState} from 'react';
import {Alert,Button,Card,Input,Select,Space,Typography} from 'antd';
import {defaultStoreAppearance,parseIntegerInput,ServiceError,validStoreAppearance,type StoreAppearance,type StoreAppearanceState,type StoreAppearanceChange,type productClient,type Session} from '@bthwani/api-client';
import {StoreHeaderWeb} from '@bthwani/brand/store-header-web';
import {AccentField} from '../appearance/AccentField';

type AuthCallbacks={onUnauthorized:()=>void;onForbidden:()=>void};
function handleAuthError(error:unknown,{onUnauthorized,onForbidden}:AuthCallbacks){
 if(error instanceof ServiceError&&error.status===401){onUnauthorized();return true}
 if(error instanceof ServiceError&&error.status===403){onForbidden();return true}
 return false;
}
export function StoreAppearancePanel({client,session,onUnauthorized,onForbidden}:{client:ReturnType<typeof productClient>;session:Session}&AuthCallbacks){
 const [input,setInput]=useState('');
 const [id,setId]=useState<number>();
 const selectedId=parseIntegerInput(input,1,Number.MAX_SAFE_INTEGER);
 return <Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Card title="اختيار المتجر">
   <Space orientation="vertical" size="small">
    <label htmlFor="store-appearance-id"><Typography.Text strong>رقم المتجر</Typography.Text></label>
    <Space wrap>
     <Input id="store-appearance-id" aria-label="رقم المتجر" inputMode="numeric" dir="ltr" placeholder="مثال: 1"
      style={{width:180}} value={input} onChange={e=>setInput(e.target.value)} onPressEnter={()=>{if(selectedId!==null)setId(selectedId)}}/>
     <Button type="primary" disabled={selectedId===null} onClick={()=>{if(selectedId!==null)setId(selectedId)}}>فتح المظهر</Button>
    </Space>
    {input.trim()&&selectedId===null?<Typography.Text type="danger" role="alert">أدخل رقم متجر صحيحًا أكبر من صفر.</Typography.Text>:null}
   </Space>
  </Card>
  {id?<Editor key={id} client={client} session={session} id={id} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>:null}
 </Space>;
}

function Editor({client,session,id,onUnauthorized,onForbidden}:{client:ReturnType<typeof productClient>;session:Session;id:number}&AuthCallbacks){
 const [data,setData]=useState<StoreAppearanceState>();
 const [draft,setDraft]=useState<StoreAppearance>(defaultStoreAppearance);
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [reload,setReload]=useState(0);
 const [restore,setRestore]=useState<string>();
 // biome-ignore lint/correctness/useExhaustiveDependencies: reload explicitly retries the appearance read.
 useEffect(()=>{
  let live=true;setData(undefined);setMessage('');
  void client.storeAppearance(session,id,true).then(
   v=>{if(live){setData(v);setDraft(v.draft)}},
   error=>{if(live&&!handleAuthError(error,{onUnauthorized,onForbidden}))setMessage('تعذر تحميل المظهر أو لا تملك صلاحية الوصول.')},
  );
  return ()=>{live=false};
 },[client,session,id,reload,onUnauthorized,onForbidden]);
 async function change(command:StoreAppearanceChange['command']){
  if(!data||busy)return;
  setBusy(true);setMessage('');
  try{
   const next=await client.changeStoreAppearance(session,id,{revision:data.revision,command,
    ...(command==='save'?{value:draft}:{}),...(command==='restore'&&restore?{restoreRevision:restore}:{})},true);
   setData(next);setDraft(next.draft);
   if(command==='restore')setRestore(undefined);
   setMessage('تمت العملية.');
  }catch(error){
   if(handleAuthError(error,{onUnauthorized,onForbidden}))return;
   setMessage(error instanceof ServiceError&&error.status===409?'تغير المظهر. أعد التحميل.':'تعذر تأكيد العملية. أعد التحميل للتحقق.');
  }
  finally{setBusy(false)}
 }
 const valid=validStoreAppearance(draft);
 const dirty=data!==undefined&&JSON.stringify(draft)!==JSON.stringify(data.draft);
 return <Card title={'مظهر المتجر #'+id}><Space orientation="vertical" size="middle" style={{width:'100%'}}>
  {message?<Alert title={message} type="info" showIcon/>:null}
  {data?<>
   <Typography.Text>الحالة {data.state==='submitted'?'قيد المراجعة':data.state==='published'?'منشور':'مسودة'}</Typography.Text>
   {data.state==='published'&&data.publishedRevision===null?<Alert type="info" showIcon title="المظهر العام لجميع المتاجر هو المنشور حالياً."/>:null}
   <Space orientation="vertical" size="small">
    <label htmlFor="store-appearance-template"><Typography.Text strong>القالب</Typography.Text></label>
    <Select id="store-appearance-template" aria-label="القالب" value={draft.template} disabled={busy}
     style={{minWidth:180}} onChange={template=>setDraft({...draft,template})}
     options={[{value:'classic',label:'تقليدي'},{value:'featured',label:'بارز'}]}/>
   </Space>
   <AccentField id="store-appearance-hex" value={draft.accent} valid={valid} disabled={busy}
    onChange={accent=>setDraft({...draft,accent})}/>
   {valid?<StoreHeaderWeb name={'المتجر #'+id} subtitle="واجهة المتجر" appearance={draft}/>:<Alert type="error" showIcon title="اختر لوناً داكناً بتباين كافٍ مع الأبيض."/>}
   <Space wrap align="center">
    <Button disabled={busy||!valid} onClick={()=>void change('save')}>حفظ المسودة</Button>
    <Button disabled={busy||data.state!=='submitted'||dirty} onClick={()=>void change('publish')}>نشر المظهر المراجع</Button>
    <Button disabled={busy||data.state!=='submitted'} onClick={()=>void change('return')}>إعادة للمسودة</Button>
    {data.state==='submitted'&&dirty?<Typography.Text type="secondary">احفظ المسودة أولًا قبل النشر.</Typography.Text>:null}
   </Space>
   {data.history.length?<Space wrap align="end">
    <Space orientation="vertical" size="small">
     <label htmlFor="store-appearance-restore"><Typography.Text strong>الإصدار السابق</Typography.Text></label>
     <Select id="store-appearance-restore" aria-label="الإصدار السابق" placeholder="اختر إصداراً" value={restore} onChange={setRestore}
      style={{minWidth:180}} options={data.history.map(v=>({value:v,label:'إصدار '+v}))}/>
    </Space>
    <Button disabled={busy||!restore} onClick={()=>void change('restore')}>استرجاع الإصدار</Button>
   </Space>:null}
  </>:null}
  <Button disabled={busy} onClick={()=>{setRestore(undefined);setReload(n=>n+1)}}>إعادة التحميل</Button>
 </Space></Card>;
}
