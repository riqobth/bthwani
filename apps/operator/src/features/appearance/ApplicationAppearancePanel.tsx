import {useEffect,useState} from 'react';
import {Alert,Button,Card,ConfigProvider,Input,Select,Space,Switch,Typography} from 'antd';
import {applicationTheme,defaultApplicationAccent,validApplicationAccent,appearanceFonts,fontFamilies,type AppearanceFont} from '@bthwani/design-tokens';
import {ServiceError,type AppearanceApp,type ApplicationAppearance,type ApplicationAppearanceState,type productClient,type Session} from '@bthwani/api-client';
import {operatorTheme} from '../../ui/theme';
import {AccentField} from './AccentField';

const apps:{value:AppearanceApp;label:string}[]=[
 {value:'customer',label:'تطبيق العميل'},{value:'merchant',label:'تطبيق التاجر'},
 {value:'captain',label:'تطبيق الكابتن'},{value:'operator',label:'لوحة المشغل'},
];
type AuthCallbacks={onUnauthorized:()=>void;onForbidden:()=>void};
function handleAuthError(error:unknown,{onUnauthorized,onForbidden}:AuthCallbacks){
 if(error instanceof ServiceError&&error.status===401){onUnauthorized();return true}
 if(error instanceof ServiceError&&error.status===403){onForbidden();return true}
 return false;
}
export function ApplicationAppearancePanel({client,session,onUnauthorized,onForbidden,initialApp='customer'}:{initialApp?:AppearanceApp;client:ReturnType<typeof productClient>;session:Session}&AuthCallbacks){
 const [app,setApp]=useState<AppearanceApp>(initialApp);
 return <Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Card title="مظهر التطبيقات">
   <Space orientation="vertical" size="small">
    <label htmlFor="appearance-app-select"><Typography.Text strong>التطبيق</Typography.Text></label>
    <Select id="appearance-app-select" aria-label="التطبيق" value={app} options={apps} onChange={setApp} style={{minWidth:220}}/>
   </Space>
  </Card>
  <Editor key={app} app={app} client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
 </Space>;
}
function Editor({app,client,session,onUnauthorized,onForbidden}:{app:AppearanceApp;client:ReturnType<typeof productClient>;session:Session}&AuthCallbacks){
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
  void client.operatorApplicationAppearance(session,app).then(
   v=>{if(live){setData(v);setDraft(v.draft)}},
   error=>{if(live&&!handleAuthError(error,{onUnauthorized,onForbidden}))setMessage('تعذر تحميل المظهر.')},
  );
  return ()=>{live=false};
 },[client,session,app,reload,onUnauthorized,onForbidden]);
 async function change(command:'save'|'publish'|'restore'){
  if(!data||busy)return;
  setBusy(true);setMessage('');
  try{
   const next=await client.changeApplicationAppearance(session,app,{revision:data.revision,command,
    ...(command==='save'?{value:draft}:{}),...(command==='restore'&&restore?{restoreRevision:restore}:{})});
   setData(next);setDraft(next.draft);
   if(command==='restore')setRestore(undefined);
   setMessage(command==='save'?'حُفظت المسودة.':command==='restore'?'اُستعيد المظهر.':'نُشر المظهر.');
   if(command!=='save')window.dispatchEvent(new Event('application-appearance-changed'));
  }catch(error){
   if(handleAuthError(error,{onUnauthorized,onForbidden}))return;
   setMessage(error instanceof ServiceError&&error.status===409?'تغير المظهر. أعد التحميل.':'تعذر تأكيد العملية. أعد التحميل للتحقق.');
  }
  finally{setBusy(false)}
 }
 const valid=validApplicationAccent(draft.accent);
 const dirty=data!==undefined&&JSON.stringify(draft)!==JSON.stringify(data.draft);
 const t=applicationTheme(mode,draft.accent);
 const selectedFont:AppearanceFont=draft.font??'readex';
 return <Card title="إعدادات المظهر"><Space orientation="vertical" size="middle" style={{width:'100%'}}>
  {message?<Alert type="info" showIcon title={message}/>:null}
  {data?<>
   <Typography.Text>الإصدار المنشور {data.publishedRevision??'الافتراضي'}</Typography.Text>
   <AccentField id="app-appearance-hex" value={draft.accent} valid={valid} disabled={busy}
    onChange={accent=>setDraft({...draft,accent})} showDefaultButton/>
   <Space orientation="vertical" size="small" style={{width:'100%'}}>
    <Typography.Text strong>نوع الخط</Typography.Text>
    <div style={{display:'flex',gap:8,flexWrap:'wrap'}}>
     {appearanceFonts.map(font=><Button key={font} disabled={busy} type={font===selectedFont?'primary':'default'}
      aria-pressed={font===selectedFont} onClick={()=>setDraft({...draft,font})}
      style={{fontFamily:fontFamilies[font].family+', sans-serif'}}>نص تجريبي · {fontFamilies[font].label}</Button>)}
    </div>
   </Space>
   {app==='merchant'?<Space><Switch aria-label="السماح للتاجر بتخصيص تطبيقه" checked={draft.personalAllowed} disabled={busy} onChange={personalAllowed=>setDraft({...draft,personalAllowed})}/><span>السماح للتاجر بتخصيص تطبيقه</span></Space>:null}
   <Space orientation="vertical" size="small">
    <label htmlFor="app-appearance-mode"><Typography.Text strong>وضع المعاينة</Typography.Text></label>
    <Select id="app-appearance-mode" aria-label="وضع المعاينة" value={mode} onChange={setMode} style={{minWidth:160}}
     options={[{value:'light',label:'فاتح'},{value:'dark',label:'داكن'}]}/>
   </Space>
   {valid?<ConfigProvider theme={operatorTheme(mode,false,draft.accent,selectedFont)}>
    <Card title="معاينة المظهر" style={{background:t.surface,color:t.text,borderColor:t.border}}>
     <Space orientation="vertical" size="small">
      <Space wrap><Button type="primary">إجراء رئيسي</Button><Button>إجراء ثانوي</Button></Space>
      <Typography.Title level={4} style={{margin:0}}>مرحبًا بك في بثواني</Typography.Title>
      <Typography.Text style={{color:t.muted}}>نص توضيحي يتحقق من التباين في الوضع المحدد.</Typography.Text>
      <Input aria-label="حقل المعاينة" value="نموذج حقل إدخال" readOnly style={{maxWidth:280}}/>
     </Space>
    </Card>
   </ConfigProvider>:<Alert type="error" showIcon title="اختر لوناً بتباين كافٍ مع الأبيض."/>}
   <Space wrap align="center">
    <Button disabled={busy||!valid} onClick={()=>void change('save')}>حفظ المسودة</Button>
    <Button type="primary" disabled={busy||dirty||data.revision==='0'} onClick={()=>void change('publish')}>نشر المسودة</Button>
    {dirty?<Typography.Text type="secondary">احفظ المسودة أولًا قبل النشر.</Typography.Text>:null}
   </Space>
   {data.history.length?<Space wrap align="end">
    <Space orientation="vertical" size="small">
     <label htmlFor="app-appearance-restore"><Typography.Text strong>الإصدار السابق</Typography.Text></label>
     <Select id="app-appearance-restore" aria-label="الإصدار السابق" placeholder="اختر إصداراً" value={restore} onChange={setRestore}
      style={{minWidth:180}} options={data.history.map(v=>({value:v,label:'إصدار '+v}))}/>
    </Space>
    <Button disabled={busy||!restore} onClick={()=>void change('restore')}>استرجاع الإصدار</Button>
   </Space>:null}
  </>:null}
  <Button disabled={busy} onClick={()=>{setRestore(undefined);setReload(n=>n+1)}}>إعادة التحميل</Button>
 </Space></Card>;
}
