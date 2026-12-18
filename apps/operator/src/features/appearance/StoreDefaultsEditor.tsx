import {useEffect,useState} from 'react';
import {Alert,Button,Card,Input,Popconfirm,Select,Space} from 'antd';
import {defaultStoreAppearance,validStoreAppearance,ServiceError,type StoreAppearance,type StoreDefaultsState,type Session,type productClient} from '@bthwani/api-client';
import {StoreHeaderWeb} from '@bthwani/brand/store-header-web';

export function StoreDefaultsEditor({client,session}:{client:ReturnType<typeof productClient>;session:Session}){
 const [data,setData]=useState<StoreDefaultsState>();
 const [draft,setDraft]=useState<StoreAppearance>(defaultStoreAppearance);
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [reload,setReload]=useState(0);
 const [restore,setRestore]=useState<string>();
 // biome-ignore lint/correctness/useExhaustiveDependencies: reload retries the read.
 useEffect(()=>{
  let live=true;setData(undefined);setMessage('');
  void client.storeDefaults(session).then(v=>{if(live){setData(v);setDraft(v.draft)}},()=>{if(live)setMessage('تعذر تحميل مظهر جميع المتاجر.')});
  return ()=>{live=false};
 },[client,session,reload]);
 async function change(command:'save'|'publish'|'restore'){
  if(!data||busy)return;
  setBusy(true);setMessage('');
  try{
   const next=await client.changeStoreDefaults(session,{revision:data.revision,command,
    ...(command==='save'?{value:draft}:{}),...(command==='restore'&&restore?{restoreRevision:restore}:{})});
   setData(next);setDraft(next.draft);setMessage(command==='save'?'حُفظت المسودة.':'نُشر مظهر جميع المتاجر.');
  }catch(error){setMessage(error instanceof ServiceError&&error.status===409?'تغير المظهر. أعد التحميل.':'تعذر تأكيد العملية. أعد التحميل للتحقق.')}
  finally{setBusy(false)}
 }
 return <Card title="مظهر جميع المتاجر"><Space orientation="vertical" size="middle" style={{width:'100%'}}>
  {message?<Alert type="info" title={message}/>:null}
  {data?<>
   <Alert type="warning" title="النشر العام يطبق المظهر على جميع المتاجر، بما فيها المتاجر ذات المظهر الفردي. يمكن تخصيص متجر مجدداً بعد النشر."/>
   <Select aria-label="القالب" value={draft.template} onChange={template=>setDraft({...draft,template})}
    options={[{value:'classic',label:'تقليدي'},{value:'featured',label:'بارز'}]}/>
   <Input aria-label="اللون بصيغة HEX" value={draft.accent} onChange={e=>setDraft({...draft,accent:e.target.value.toUpperCase()})}/>
   {validStoreAppearance(draft)?<StoreHeaderWeb name="واجهة المتجر" subtitle="معاينة" appearance={draft}/>:<Alert type="error" title="اختر لوناً داكناً بتباين كافٍ مع الأبيض."/>}
   <Space wrap>
    <Button disabled={busy||!validStoreAppearance(draft)} onClick={()=>void change('save')}>حفظ المسودة</Button>
    <Popconfirm title="تطبيق المظهر على جميع المتاجر؟" onConfirm={()=>void change('publish')}>
     <Button type="primary" disabled={busy||data.revision==='0'||JSON.stringify(draft)!==JSON.stringify(data.draft)}>نشر للجميع</Button>
    </Popconfirm>
   </Space>
   {data.history.length?<Space wrap>
    <Select aria-label="الإصدار السابق" placeholder="اختر إصداراً" value={restore} onChange={setRestore} options={data.history.map(v=>({value:v,label:'إصدار '+v}))}/>
    <Popconfirm title="استعادة المظهر لجميع المتاجر؟" onConfirm={()=>void change('restore')}>
     <Button disabled={busy||!restore}>استرجاع للجميع</Button>
    </Popconfirm>
   </Space>:null}
  </>:null}
  <Button disabled={busy} onClick={()=>setReload(n=>n+1)}>إعادة التحميل</Button>
 </Space></Card>;
}
