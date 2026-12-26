import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Popconfirm,Select,Space,Typography} from 'antd';
import {defaultStoreAppearance,moveStoreSection,sameStoreAppearance,storeSections,validStoreAppearance,ServiceError,
 type StoreAppearance,type StoreDefaultsState,type productClient,type Session} from '@bthwani/api-client';
import {defaultApplicationAccent} from '@bthwani/design-tokens';
import {AccentField} from './AccentField';
import {ApplicationPreview} from './ApplicationPreview';
import {OperatorWriteScope} from '../session/OperatorWriteScope';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Props={client:ReturnType<typeof productClient>;session:Session;onUnauthorized:()=>void;onForbidden:()=>void};
export function StoreDefaultsPanel(props:Props){
 return <OperatorWriteScope {...props} active>{scope=><Editor key={scope} {...props}/>}</OperatorWriteScope>;
}

function Editor({client,session,onUnauthorized,onForbidden}:Props){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [data,setData]=useState<StoreDefaultsState>();
 const [draft,setDraft]=useState<StoreAppearance>(defaultStoreAppearance);
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [needsReload,setNeedsReload]=useState(false);
 const [reload,setReload]=useState(0);
 const [restore,setRestore]=useState<string>();
 const pending=useRef<StoreAppearance|null>(null);
 const [recovery,setRecovery]=useState<StoreAppearance|null>(null);
 const [announcement,setAnnouncement]=useState('');
 // biome-ignore lint/correctness/useExhaustiveDependencies: reload requests a fresh revision.
 useEffect(()=>{
  let live=true;setData(undefined);setMessage('');
  void client.storeDefaults(session).then(value=>{
   if(!live)return;
   const previous=pending.current;pending.current=null;
   setRecovery(previous&&!sameStoreAppearance(previous,value.draft)?previous:null);
   setData(value);setDraft(value.draft);setNeedsReload(false);
   if(previous)setMessage(sameStoreAppearance(previous,value.draft)?'تطابق النسخة الحالية تعديلاتك.':'راجع خيار استعادة تعديلاتك.');
  },error=>{
   if(!live)return;
   if(handle(error)){if(error instanceof ServiceError&&error.status===403)setMessage('لا تتوفر صلاحية الوصول إلى المظهر العام.');}
   else setMessage('تعذّر تحميل المظهر العام للمتاجر.');
  });
  return ()=>{live=false};
 },[client,session,reload,handle]);
 const dirty=!!data&&!sameStoreAppearance(draft,data.draft);
 const locked=busy||needsReload||!!recovery;
 const valid=validStoreAppearance(draft);
 async function change(command:'save'|'publish'|'restore'){
  if(!data||locked||!valid||(command!=='save'&&dirty)||(command==='restore'&&!restore))return;
  setBusy(true);setMessage('');
  try{
   const next=await client.changeStoreDefaults(session,{revision:data.revision,command,
    ...(command==='save'?{value:draft}:{}),...(command==='restore'&&restore?{restoreRevision:restore}:{})});
   setData(next);setDraft(next.draft);setRestore(undefined);
   setMessage(command==='save'?'حُفظت المسودة.':command==='publish'?'نُشر المظهر العام.':'اُستعيد المظهر العام.');
  }catch(error){
   if(handle(error)){
    if(error instanceof ServiceError&&error.status===403)setMessage('لا تتوفر صلاحية تعديل المظهر العام.');
    return;
   }
   if(command==='save')pending.current=draft;
   setNeedsReload(true);
   setMessage(error instanceof ServiceError&&error.status===409?'تغير المظهر. أعد التحميل.':'تعذر تأكيد العملية. أعد التحميل للتحقق.');
  }finally{setBusy(false)}
 }
 function reloadCurrent(){
  if(dirty&&!recovery)pending.current=draft;
  else if(recovery)pending.current=recovery;
  setRestore(undefined);setReload(n=>n+1);
 }
 function move(section:ReturnType<typeof storeSections>[number],offset:-1|1){
  const next=moveStoreSection(draft,section,offset);setDraft(next);
  setAnnouncement(`موضع القسم ${storeSections(next).indexOf(section)+1} من ${storeSections(next).length}`);
 }
 return <Card title="المظهر العام لجميع المتاجر"><Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Typography.Text>ينطبق النشر العام على جميع المتاجر، وتظل تغييرات كل متجر المنشورة بعده ذات أولوية.</Typography.Text>
  {message?<Alert type="info" showIcon title={message}/>:null}
  {data?<>
   {recovery?<Alert type="info" title="توجد تعديلات محلية تختلف عن النسخة الحالية." description={<Space wrap>
    <Button onClick={()=>{setDraft(recovery);setRecovery(null);setMessage('استُعيدت تعديلاتك محليًا. راجعها قبل الحفظ.')}}>استعادة تعديلاتك</Button>
    <Button onClick={()=>setRecovery(null)}>استخدام النسخة الحالية</Button>
   </Space>}/>:null}
   <Space wrap>{(['classic','featured'] as const).map(template=><Button key={template} disabled={locked}
    type={draft.template===template?'primary':'default'} aria-pressed={draft.template===template}
    onClick={()=>setDraft({...draft,template})}>{template==='classic'?'تقليدي':'بارز'}</Button>)}</Space>
   <Typography.Text strong>ترتيب الأقسام الاختيارية</Typography.Text>
   <output aria-live="polite">{announcement}</output>
   {storeSections(draft).map((section,index)=><Space key={section} wrap>
    <Typography.Text>{section==='campaigns'?'العروض المروّجة':'حزم المتجر'}</Typography.Text>
    <Button disabled={locked||index===0} onClick={()=>move(section,-1)}>تقديم {section==='campaigns'?'العروض':'الحزم'}</Button>
    <Button disabled={locked||index===storeSections(draft).length-1} onClick={()=>move(section,1)}>تأخير {section==='campaigns'?'العروض':'الحزم'}</Button>
   </Space>)}
   <AccentField id="global-store-appearance-hex" value={draft.accent} valid={valid} disabled={locked}
    onChange={accent=>setDraft({...draft,accent})}/>
   {!valid?<Alert type="error" title="أدخل لونًا بصيغة HEX صحيحة."/>:null}
   {valid?<ApplicationPreview app="customer" value={{accent:defaultApplicationAccent}} store={draft}
    publishedStore={data.published} storePreview/>:null}
   <Space wrap>
    <Button disabled={locked||!valid} onClick={()=>void change('save')}>حفظ المسودة</Button>
    <Popconfirm title="تأكيد نشر المظهر العام" description="سيصبح هذا المظهر أساسًا لجميع المتاجر ويحل محل المنشورات الفردية السابقة."
     okText="تأكيد النشر" cancelText="إلغاء" onConfirm={()=>void change('publish')}>
     <Button type="primary" disabled={locked||dirty||data.revision==='0'}>نشر المظهر العام</Button>
    </Popconfirm>
   </Space>
   {dirty?<Typography.Text type="secondary">احفظ المسودة أولًا قبل النشر.</Typography.Text>:null}
   {data.history.length?<Space wrap>
    <Select aria-label="الإصدار العام السابق" placeholder="اختر إصداراً" value={restore} onChange={setRestore} disabled={locked}
     style={{minWidth:180}} options={data.history.map(value=>({value,label:`إصدار ${value}`}))}/>
    <Popconfirm title="تأكيد استرجاع المظهر العام" description="سيُنشر الإصدار المختار لجميع المتاجر."
     okText="تأكيد الاسترجاع" cancelText="إلغاء" onConfirm={()=>void change('restore')}>
     <Button disabled={locked||dirty||!restore}>استرجاع الإصدار</Button>
    </Popconfirm>
   </Space>:null}
  </>:null}
  <Button disabled={busy} onClick={reloadCurrent}>إعادة التحميل</Button>
 </Space></Card>;
}
