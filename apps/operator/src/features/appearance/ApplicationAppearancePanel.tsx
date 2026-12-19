import {useEffect,useState} from 'react';
import {Alert,Button,Card,ConfigProvider,Input,Select,Space,Switch,Typography} from 'antd';
import {applicationTheme,defaultApplicationAccent,validApplicationAccent} from '@bthwani/design-tokens';
import {ServiceError,type AppearanceApp,type ApplicationAppearance,type ApplicationAppearanceState,type productClient,type Session} from '@bthwani/api-client';
import {operatorTheme} from '../../ui/theme';

const apps:{value:AppearanceApp;label:string}[]=[
 {value:'customer',label:'تطبيق العميل'},{value:'merchant',label:'تطبيق التاجر'},
 {value:'captain',label:'تطبيق الكابتن'},{value:'operator',label:'لوحة المشغل'},
];
export function ApplicationAppearancePanel({client,session}:{client:ReturnType<typeof productClient>;session:Session}){
 const [app,setApp]=useState<AppearanceApp>('customer');
 return <Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Card title="مظهر التطبيقات"><Select aria-label="التطبيق" value={app} options={apps} onChange={setApp}/></Card>
  <Editor key={app} app={app} client={client} session={session}/>
 </Space>;
}
function Editor({app,client,session}:{app:AppearanceApp;client:ReturnType<typeof productClient>;session:Session}){
 const [data,setData]=useState<ApplicationAppearanceState>();
 const [draft,setDraft]=useState<ApplicationAppearance>({accent:defaultApplicationAccent,personalAllowed:app==='merchant'});
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [reload,setReload]=useState(0);
 const [restore,setRestore]=useState<string>();
 const [mode,setMode]=useState<'light'|'dark'>('light');
 // biome-ignore lint/correctness/useExhaustiveDependencies: reload explicitly retries the read.
 useEffect(()=>{
  let live=true;setData(undefined);setMessage('');
  void client.operatorApplicationAppearance(session,app).then(v=>{if(live){setData(v);setDraft(v.draft)}},()=>{if(live)setMessage('تعذر تحميل المظهر.')});
  return ()=>{live=false};
 },[client,session,app,reload]);
 async function change(command:'save'|'publish'|'restore'){
  if(!data||busy)return;
  setBusy(true);setMessage('');
  try{
   const next=await client.changeApplicationAppearance(session,app,{revision:data.revision,command,
    ...(command==='save'?{value:draft}:{}),...(command==='restore'&&restore?{restoreRevision:restore}:{})});
   setData(next);setDraft(next.draft);setMessage(command==='save'?'حُفظت المسودة.':'نُشر المظهر.');
   if(command!=='save')window.dispatchEvent(new Event('application-appearance-changed'));
  }catch(error){setMessage(error instanceof ServiceError&&error.status===409?'تغير المظهر. أعد التحميل.':'تعذر تأكيد العملية. أعد التحميل للتحقق.')}
  finally{setBusy(false)}
 }
 const valid=validApplicationAccent(draft.accent);
 const t=applicationTheme(mode,draft.accent);
 return <Card title="إعدادات المظهر"><Space orientation="vertical" size="middle" style={{width:'100%'}}>
  {message?<Alert type="info" title={message}/>:null}
  {data?<>
   <Typography.Text>الإصدار المنشور {data.publishedRevision??'الافتراضي'}</Typography.Text>
   <Input aria-label="اللون بصيغة HEX" value={draft.accent} disabled={busy} onChange={e=>setDraft({...draft,accent:e.target.value.toUpperCase()})}/>
   {app==='merchant'?<Space><Switch checked={draft.personalAllowed} disabled={busy} onChange={personalAllowed=>setDraft({...draft,personalAllowed})}/>السماح للتاجر بتخصيص تطبيقه</Space>:null}
   <Button onClick={()=>setDraft({...draft,accent:defaultApplicationAccent})}>اللون الافتراضي</Button>
   <Select aria-label="وضع المعاينة" value={mode} onChange={setMode} options={[{value:'light',label:'فاتح'},{value:'dark',label:'داكن'}]}/>
   {valid?<ConfigProvider theme={operatorTheme(mode,false,draft.accent)}>
    <Card title="معاينة الألوان" style={{background:t.surface,color:t.text}}>
     <Space><Button type="primary">إجراء رئيسي</Button><Button>إجراء ثانوي</Button></Space>
    </Card>
   </ConfigProvider>:<Alert type="error" title="اختر لوناً بتباين كافٍ مع الأبيض."/>}
   <Space wrap>
    <Button disabled={busy||!valid} onClick={()=>void change('save')}>حفظ المسودة</Button>
    <Button type="primary" disabled={busy||JSON.stringify(draft)!==JSON.stringify(data.draft)||data.revision==='0'} onClick={()=>void change('publish')}>نشر المسودة</Button>
   </Space>
   {data.history.length?<Space wrap>
    <Select aria-label="الإصدار السابق" placeholder="اختر إصداراً" value={restore} onChange={setRestore} options={data.history.map(v=>({value:v,label:'إصدار '+v}))}/>
    <Button disabled={busy||!restore} onClick={()=>void change('restore')}>استرجاع الإصدار</Button>
   </Space>:null}
  </>:null}
  <Button disabled={busy} onClick={()=>{setRestore(undefined);setReload(n=>n+1)}}>إعادة التحميل</Button>
 </Space></Card>;
}
