import {useEffect,useState} from 'react';
import {Alert,Button,Card,Popconfirm,Select,Space,Switch,Typography} from 'antd';
import {defaultApplicationAccent,validApplicationAccent,appearanceFonts,fontFamilies,type AppearanceFont} from '@bthwani/design-tokens';
import {ServiceError,type AppearanceApp,type ApplicationAppearance,type ApplicationAppearanceState,type productClient,type Session} from '@bthwani/api-client';
import {ApplicationPreview} from './ApplicationPreview';
import {BannerPreviewEditor} from './BannerPreviewEditor';
import type {PreviewBanner} from '@bthwani/experience';
import './appearance.css';
import {AccentField} from './AccentField';
import {PersonalizationComparison} from './PersonalizationComparison';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

const apps:{value:AppearanceApp;label:string}[]=[
 {value:'customer',label:'تطبيق العميل'},{value:'merchant',label:'تطبيق التاجر'},
 {value:'captain',label:'تطبيق الكابتن'},{value:'operator',label:'لوحة المشغل'},
];
type AuthCallbacks={onUnauthorized:()=>void;onForbidden:()=>void};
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
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [data,setData]=useState<ApplicationAppearanceState>();
 const [draft,setDraft]=useState<ApplicationAppearance>({accent:defaultApplicationAccent,personalAllowed:app==='merchant'});
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [needsReload,setNeedsReload]=useState(false);
 const [reload,setReload]=useState(0);
 const [restore,setRestore]=useState<string>();
 const [banner,setBanner]=useState<PreviewBanner>();
 // biome-ignore lint/correctness/useExhaustiveDependencies: reload explicitly retries the read.
 useEffect(()=>{
  let live=true;setData(undefined);setMessage('');
  void client.operatorApplicationAppearance(session,app).then(
   v=>{if(live){setData(v);setDraft(v.draft);setNeedsReload(false)}},
   error=>{if(!live)return;if(handleScopedError(error)){if(error instanceof ServiceError&&error.status===403)setMessage('لا تتوفر صلاحية الوصول إلى إعدادات المظهر لهذا الحساب.')}else setMessage('تعذر تحميل المظهر.')},
  );
  return ()=>{live=false};
 },[client,session,app,reload,handleScopedError]);
 async function change(command:'save'|'publish'|'restore'){
  if(!data||busy||needsReload)return;
  setBusy(true);setMessage('');
  try{
   const next=await client.changeApplicationAppearance(session,app,{revision:data.revision,command,
    ...(command==='save'?{value:draft}:{}),...(command==='restore'&&restore?{restoreRevision:restore}:{})});
   setData(next);setDraft(next.draft);
   if(command==='restore')setRestore(undefined);
   setMessage(command==='save'?'حُفظت المسودة.':command==='restore'?'اُستعيد المظهر.':'نُشر المظهر.');
   if(command!=='save')window.dispatchEvent(new Event('application-appearance-changed'));
  }catch(error){
   if(handleScopedError(error)){if(error instanceof ServiceError&&error.status===403)setMessage('لا تتوفر صلاحية تعديل إعدادات المظهر لهذا الحساب.');return;}
   setNeedsReload(true);
   setMessage(error instanceof ServiceError&&error.status===409?'تغير المظهر. أعد التحميل.':'تعذر تأكيد العملية. أعد التحميل للتحقق.');
  }
  finally{setBusy(false)}
 }
 const valid=validApplicationAccent(draft.accent);
 const dirty=data!==undefined&&JSON.stringify(draft)!==JSON.stringify(data.draft);
 const policyChanged=app==='merchant'&&data!==undefined&&data.draft.personalAllowed!==data.published.personalAllowed;
 const publishButton=<Button type="primary" disabled={busy||needsReload||dirty||!data||data.revision==='0'}
  onClick={policyChanged?undefined:()=>void change('publish')}>نشر المسودة</Button>;

 const selectedFont:AppearanceFont=draft.font??'readex';
 return <Card title="إعدادات المظهر"><Space orientation="vertical" size="middle" style={{width:'100%'}}>
  {message?<Alert type="info" showIcon title={message}/>:null}
  {data?<div className="appearance-workspace">
   <div className="appearance-controls"><Space orientation="vertical" size="middle" style={{width:'100%'}}>
   <Typography.Text>الإصدار المنشور {data.publishedRevision??'الافتراضي'}</Typography.Text>
   <AccentField id="app-appearance-hex" value={draft.accent} valid={valid} disabled={busy||needsReload}
    onChange={accent=>setDraft({...draft,accent})} showDefaultButton/>
   <Space orientation="vertical" size="small" style={{width:'100%'}}>
    <Typography.Text strong>نوع الخط</Typography.Text>
    <div style={{display:'flex',gap:8,flexWrap:'wrap'}}>
     {appearanceFonts.map(font=><Button key={font} disabled={busy||needsReload} type={font===selectedFont?'primary':'default'}
      aria-pressed={font===selectedFont} onClick={()=>setDraft({...draft,font})}
      style={{fontFamily:fontFamilies[font].family+', sans-serif'}}>نص تجريبي · {fontFamilies[font].label}</Button>)}
    </div>
   </Space>
   {app==='merchant'?<Space><Switch aria-label="السماح للتاجر بتخصيص تطبيقه" checked={draft.personalAllowed} disabled={busy||needsReload} onChange={personalAllowed=>setDraft({...draft,personalAllowed})}/><span>السماح للتاجر بتخصيص تطبيقه</span></Space>:null}
   {app==='merchant'?<PersonalizationComparison data={data} draft={draft}/>:null}
   {!valid?<Alert type="error" title="أدخل لونًا بصيغة HEX صحيحة."/>:null}
   <Space wrap align="center">
    <Button disabled={busy||needsReload||!valid} onClick={()=>void change('save')}>حفظ المسودة</Button>
    {policyChanged?<Popconfirm title="تأكيد نشر سياسة تخصيص التاجر"
     description={data.draft.personalAllowed?'سيتمكن التجار من استخدام تفضيلاتهم الشخصية المحفوظة.':'ستُستخدم ألوان المنصة لدى جميع التجار. تبقى تفضيلاتهم محفوظة.'}
     okText="تأكيد النشر" cancelText="إلغاء" onConfirm={()=>void change('publish')}>{publishButton}</Popconfirm>:publishButton}
    {dirty?<Typography.Text type="secondary">احفظ المسودة أولًا قبل النشر.</Typography.Text>:null}
   </Space>
   {data.history.length?<Space wrap align="end">
    <Space orientation="vertical" size="small">
     <label htmlFor="app-appearance-restore"><Typography.Text strong>الإصدار السابق</Typography.Text></label>
     <Select id="app-appearance-restore" aria-label="الإصدار السابق" placeholder="اختر إصداراً" value={restore} onChange={setRestore} disabled={busy||needsReload}
      style={{minWidth:180}} options={data.history.map(v=>({value:v,label:'إصدار '+v}))}/>
    </Space>
    {app==='merchant'?<Popconfirm title="تأكيد استرجاع مظهر التاجر"
     description="سيُنشر الإصدار المختار فورًا وقد يغيّر السماح بالتخصيص الشخصي. تبقى التفضيلات محفوظة."
     okText="تأكيد الاسترجاع" cancelText="إلغاء" onConfirm={()=>void change('restore')}>
     <Button disabled={busy||needsReload||!restore}>استرجاع الإصدار</Button>
    </Popconfirm>:<Button disabled={busy||needsReload||!restore} onClick={()=>void change('restore')}>استرجاع الإصدار</Button>}
   </Space>:null}
   </Space></div>
   <div className="appearance-canvas">
    <ApplicationPreview app={app} value={{accent:valid?draft.accent:data.draft.accent,font:selectedFont}} published={data.published} banner={banner}/>
    {app==='customer'?<BannerPreviewEditor client={client} session={session} onChange={setBanner}
     onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>:null}
   </div>
  </div>:null}
  <Button disabled={busy} onClick={()=>{setRestore(undefined);setReload(n=>n+1)}}>إعادة التحميل</Button>
 </Space></Card>;
}
