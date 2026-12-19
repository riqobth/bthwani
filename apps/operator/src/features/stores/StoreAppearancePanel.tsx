import {useEffect,useState} from 'react';
import {Alert,Button,Card,Input,Select,Space,Typography} from 'antd';
import {defaultStoreAppearance,parseIntegerInput,ServiceError,validStoreAppearance,type StoreAppearance,type StoreAppearanceState,type StoreAppearanceChange,type productClient,type Session} from '@bthwani/api-client';
import {StoreHeaderWeb} from '@bthwani/brand/store-header-web';

export function StoreAppearancePanel({client,session}:{client:ReturnType<typeof productClient>;session:Session}){
 const [input,setInput]=useState('');
 const [id,setId]=useState<number>();
 const selectedId=parseIntegerInput(input,1,Number.MAX_SAFE_INTEGER);
 return <Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Card title="اختيار المتجر"><Space wrap>
   <Input aria-label="رقم المتجر" inputMode="numeric" value={input} onChange={e=>setInput(e.target.value)} onPressEnter={()=>{if(selectedId!==null)setId(selectedId)}}/>
   <Button type="primary" disabled={selectedId===null} onClick={()=>{if(selectedId!==null)setId(selectedId)}}>فتح المظهر</Button>
  </Space>{input.trim()&&selectedId===null?<Typography.Text type="danger" role="alert">أدخل رقم متجر صحيحًا أكبر من صفر.</Typography.Text>:null}</Card>
  {id?<Editor key={id} client={client} session={session} id={id}/>:null}
 </Space>;
}

function Editor({client,session,id}:{client:ReturnType<typeof productClient>;session:Session;id:number}){
 const [data,setData]=useState<StoreAppearanceState>();
 const [draft,setDraft]=useState<StoreAppearance>(defaultStoreAppearance);
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [reload,setReload]=useState(0);
 const [restore,setRestore]=useState<string>();
 // biome-ignore lint/correctness/useExhaustiveDependencies: reload explicitly retries the appearance read.
 useEffect(()=>{
  let live=true;setData(undefined);setMessage('');
  void client.storeAppearance(session,id,true).then(v=>{if(live){setData(v);setDraft(v.draft)}},()=>{if(live)setMessage('تعذر تحميل المظهر أو لا تملك صلاحية الوصول.')});
  return ()=>{live=false};
 },[client,session,id,reload]);
 async function change(command:StoreAppearanceChange['command']){
  if(!data||busy)return;
  setBusy(true);setMessage('');
  try{
   const next=await client.changeStoreAppearance(session,id,{revision:data.revision,command,
    ...(command==='save'?{value:draft}:{}),...(command==='restore'&&restore?{restoreRevision:restore}:{})},true);
   setData(next);setDraft(next.draft);setMessage('تمت العملية.');
  }catch(error){setMessage(error instanceof ServiceError&&error.status===409?'تغير المظهر. أعد التحميل.':'تعذر تأكيد العملية. أعد التحميل للتحقق.')}
  finally{setBusy(false)}
 }
 return <Card title={'مظهر المتجر #'+id}><Space orientation="vertical" size="middle" style={{width:'100%'}}>
  {message?<Alert title={message} type="info" showIcon/>:null}
  {data?<>
   <Typography.Text>الحالة {data.state==='submitted'?'قيد المراجعة':data.state==='published'?'منشور':'مسودة'}</Typography.Text>
   {data.state==='published'&&data.publishedRevision===null?<Alert type="info" title="المظهر العام لجميع المتاجر هو المنشور حالياً."/>:null}
   <Select aria-label="القالب" value={draft.template} disabled={busy} onChange={template=>setDraft({...draft,template})}
    options={[{value:'classic',label:'تقليدي'},{value:'featured',label:'بارز'}]}/>
   <Input aria-label="اللون بصيغة HEX" value={draft.accent} disabled={busy} onChange={e=>setDraft({...draft,accent:e.target.value.toUpperCase()})}/>
   {validStoreAppearance(draft)?<StoreHeaderWeb name={'المتجر #'+id} subtitle="واجهة المتجر" appearance={draft}/>:<Alert type="error" title="اختر لوناً داكناً بتباين كافٍ مع الأبيض."/>}
   <Space wrap>
    <Button disabled={busy||!validStoreAppearance(draft)} onClick={()=>void change('save')}>حفظ المسودة</Button>
    <Button disabled={busy||data.state!=='submitted'||JSON.stringify(draft)!==JSON.stringify(data.draft)} onClick={()=>void change('publish')}>نشر المظهر المراجع</Button>
    <Button disabled={busy||data.state!=='submitted'} onClick={()=>void change('return')}>إعادة للمسودة</Button>
   </Space>
   {data.history.length?<Space wrap>
    <Select aria-label="الإصدار السابق" placeholder="اختر إصداراً" value={restore} onChange={setRestore}
     options={data.history.map(v=>({value:v,label:'إصدار '+v}))}/>
    <Button disabled={busy||!restore} onClick={()=>void change('restore')}>استرجاع الإصدار</Button>
   </Space>:null}
  </>:null}
  <Button disabled={busy} onClick={()=>{setRestore(undefined);setReload(n=>n+1)}}>إعادة التحميل</Button>
 </Space></Card>;
}
