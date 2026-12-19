import {useEffect,useState} from 'react';
import {Alert,Button,Card,Popconfirm,Select,Space,Typography} from 'antd';
import {defaultStoreAppearance,validStoreAppearance,ServiceError,type StoreAppearance,type StoreDefaultsState,type Session,type productClient} from '@bthwani/api-client';
import {StoreHeaderWeb} from '@bthwani/brand/store-header-web';
import {AccentField} from './AccentField';

type AuthCallbacks={onUnauthorized:()=>void;onForbidden:()=>void};
function handleAuthError(error:unknown,{onUnauthorized,onForbidden}:AuthCallbacks){
 if(error instanceof ServiceError&&error.status===401){onUnauthorized();return true}
 if(error instanceof ServiceError&&error.status===403){onForbidden();return true}
 return false;
}
export function StoreDefaultsEditor({client,session,onUnauthorized,onForbidden}:{client:ReturnType<typeof productClient>;session:Session}&AuthCallbacks){
 const [data,setData]=useState<StoreDefaultsState>();
 const [draft,setDraft]=useState<StoreAppearance>(defaultStoreAppearance);
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [reload,setReload]=useState(0);
 const [restore,setRestore]=useState<string>();
 // biome-ignore lint/correctness/useExhaustiveDependencies: reload retries the read.
 useEffect(()=>{
  let live=true;setData(undefined);setMessage('');
  void client.storeDefaults(session).then(
   v=>{if(live){setData(v);setDraft(v.draft)}},
   error=>{if(live&&!handleAuthError(error,{onUnauthorized,onForbidden}))setMessage('تعذر تحميل مظهر جميع المتاجر.')},
  );
  return ()=>{live=false};
 },[client,session,reload,onUnauthorized,onForbidden]);
 async function change(command:'save'|'publish'|'restore'){
  if(!data||busy)return;
  setBusy(true);setMessage('');
  try{
   const next=await client.changeStoreDefaults(session,{revision:data.revision,command,
    ...(command==='save'?{value:draft}:{}),...(command==='restore'&&restore?{restoreRevision:restore}:{})});
   setData(next);setDraft(next.draft);
   if(command==='restore')setRestore(undefined);
   setMessage(command==='save'?'حُفظت المسودة.':command==='restore'?'اُستعيد مظهر جميع المتاجر.':'نُشر مظهر جميع المتاجر.');
  }catch(error){
   if(handleAuthError(error,{onUnauthorized,onForbidden}))return;
   setMessage(error instanceof ServiceError&&error.status===409?'تغير المظهر. أعد التحميل.':'تعذر تأكيد العملية. أعد التحميل للتحقق.');
  }
  finally{setBusy(false)}
 }
 const valid=validStoreAppearance(draft);
 const dirty=data!==undefined&&JSON.stringify(draft)!==JSON.stringify(data.draft);
 return <Card title="مظهر جميع المتاجر"><Space orientation="vertical" size="middle" style={{width:'100%'}}>
  {message?<Alert type="info" showIcon title={message}/>:null}
  {data?<>
   <Alert type="warning" showIcon title="النشر العام يطبق المظهر على جميع المتاجر، بما فيها المتاجر ذات المظهر الفردي. يمكن تخصيص متجر مجدداً بعد النشر."/>
   <Space orientation="vertical" size="small">
    <label htmlFor="store-defaults-template"><Typography.Text strong>القالب</Typography.Text></label>
    <Select id="store-defaults-template" aria-label="القالب" value={draft.template} disabled={busy}
     style={{minWidth:180}} onChange={template=>setDraft({...draft,template})}
     options={[{value:'classic',label:'تقليدي'},{value:'featured',label:'بارز'}]}/>
   </Space>
   <AccentField id="store-defaults-hex" value={draft.accent} valid={valid} disabled={busy}
    onChange={accent=>setDraft({...draft,accent})}/>
   {valid?<StoreHeaderWeb name="واجهة المتجر" subtitle="معاينة" appearance={draft}/>:<Alert type="error" showIcon title="اختر لوناً داكناً بتباين كافٍ مع الأبيض."/>}
   <Space wrap align="center">
    <Button disabled={busy||!valid} onClick={()=>void change('save')}>حفظ المسودة</Button>
    <Popconfirm title="تطبيق المظهر على جميع المتاجر؟" onConfirm={()=>void change('publish')}>
     <Button type="primary" disabled={busy||data.revision==='0'||dirty}>نشر للجميع</Button>
    </Popconfirm>
    {dirty?<Typography.Text type="secondary">احفظ المسودة أولًا قبل النشر.</Typography.Text>:null}
   </Space>
   {data.history.length?<Space wrap align="end">
    <Space orientation="vertical" size="small">
     <label htmlFor="store-defaults-restore"><Typography.Text strong>الإصدار السابق</Typography.Text></label>
     <Select id="store-defaults-restore" aria-label="الإصدار السابق" placeholder="اختر إصداراً" value={restore} onChange={setRestore}
      style={{minWidth:180}} options={data.history.map(v=>({value:v,label:'إصدار '+v}))}/>
    </Space>
    <Popconfirm title="استعادة المظهر لجميع المتاجر؟" onConfirm={()=>void change('restore')}>
     <Button disabled={busy||!restore}>استرجاع للجميع</Button>
    </Popconfirm>
   </Space>:null}
  </>:null}
  <Button disabled={busy} onClick={()=>{setRestore(undefined);setReload(n=>n+1)}}>إعادة التحميل</Button>
 </Space></Card>;
}
