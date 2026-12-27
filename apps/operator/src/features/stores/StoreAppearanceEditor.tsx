import {StoreMediaEditor} from './StoreMediaEditor';
import {ApplicationPreview} from '../appearance/ApplicationPreview';
import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Select,Space,Typography} from 'antd';
import {defaultStoreAppearance,storeSections,sameStoreAppearance,moveStoreSection,ServiceError,validStoreAppearance,type StoreAppearance,type StoreAppearanceState,type StoreAppearanceChange,type productClient,type Session} from '@bthwani/api-client';
import {defaultApplicationAccent} from '@bthwani/design-tokens';
import {AccentField} from '../appearance/AccentField';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';
import {OperatorWriteScope} from '../session/OperatorWriteScope';

type AuthCallbacks={onUnauthorized:()=>void;onForbidden:()=>void};
type Props={client:ReturnType<typeof productClient>;session:Session;id:number;name:string}&AuthCallbacks;
export function StoreAppearanceEditor(props:Props){
 return <OperatorWriteScope {...props} active>{scope=><ScopedStoreAppearanceEditor key={`${scope}:${props.id}`} {...props}/>}</OperatorWriteScope>;
}
function ScopedStoreAppearanceEditor({client,session,id,name,onUnauthorized,onForbidden}:Props){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [published,setPublished]=useState<StoreAppearance>();
 const [data,setData]=useState<StoreAppearanceState>();
 const [draft,setDraft]=useState<StoreAppearance>(defaultStoreAppearance);
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [needsReload,setNeedsReload]=useState(false);
 const pendingRecovery=useRef<StoreAppearance|null>(null);
 const [recoveryDraft,setRecoveryDraft]=useState<StoreAppearance|null>(null);
 const [reload,setReload]=useState(0);
 const [restore,setRestore]=useState<string>();
 const [reorderAnnouncement,setReorderAnnouncement]=useState('');
 // biome-ignore lint/correctness/useExhaustiveDependencies: reload explicitly retries the appearance read.
 useEffect(()=>{
  let live=true;setData(undefined);setMessage('');
  void client.publicStoreAppearance(id).then(v=>{if(live)setPublished(v)},()=>{if(live)setPublished(undefined)});
  void client.storeAppearance(session,id,true).then(
   v=>{if(live){
    const previous=pendingRecovery.current;
    setRecoveryDraft(previous&&!sameStoreAppearance(previous,v.draft)?previous:null);
    pendingRecovery.current=null;
    setData(v);setDraft(v.draft);setNeedsReload(false);
    if(previous)setMessage(sameStoreAppearance(previous,v.draft)?'تطابق النسخة الحالية تعديلاتك.':'تم تحميل النسخة الحالية. راجع خيار استعادة تعديلاتك.');
   }},
   error=>{if(!live)return;if(handleScopedError(error)){if(error instanceof ServiceError&&error.status===403)setMessage('لا تتوفر صلاحية الوصول إلى مظهر هذا المتجر.')}else setMessage('تعذر تحميل المظهر أو لا تملك صلاحية الوصول.')},
  );
  return ()=>{live=false};
 },[client,session,id,reload,handleScopedError]);
 async function change(command:StoreAppearanceChange['command']){
  if(!data||busy||needsReload)return;
  setBusy(true);setMessage('');
  try{
   const next=await client.changeStoreAppearance(session,id,{revision:data.revision,command,
    ...(command==='save'?{value:draft}:{}),...(command==='restore'&&restore?{restoreRevision:restore}:{})},true);
   setData(next);setDraft(next.draft);
   if(command==='publish'||command==='restore')setPublished(next.draft);
   if(command==='restore')setRestore(undefined);
   setMessage('تمت العملية.');
  }catch(error){
   if(handleScopedError(error)){if(error instanceof ServiceError&&error.status===403)setMessage('لا تتوفر صلاحية تعديل مظهر هذا المتجر.');return;}
   if(command==='save')pendingRecovery.current=draft;
   setNeedsReload(true);
   setMessage(error instanceof ServiceError&&error.status===409?'تغير المظهر. أعد التحميل.':'تعذر تأكيد العملية. أعد التحميل للتحقق.');
  }
  finally{setBusy(false)}
 }
 const valid=validStoreAppearance(draft);
 const dirty=data!==undefined&&!sameStoreAppearance(draft,data.draft);
 const locked=busy||needsReload||!!recoveryDraft;
 function reloadCurrent(){
  if(dirty&&!recoveryDraft)pendingRecovery.current=draft;
  else if(recoveryDraft)pendingRecovery.current=recoveryDraft;
  setRestore(undefined);setReload(n=>n+1);
 }
 return <><Card title={`مظهر المتجر #${id}`}><Space orientation="vertical" size="middle" style={{width:'100%'}}>
  {message?<Alert title={message} type="info" showIcon/>:null}
  {data?<>
   {recoveryDraft?<Alert type="info" showIcon title="توجد تعديلات محلية تختلف عن النسخة الحالية."
    description={<Space wrap>
     <Button onClick={()=>{setDraft(recoveryDraft);setRecoveryDraft(null);setMessage('استُعيدت تعديلاتك محليًا. راجعها قبل الحفظ.')}}>استعادة تعديلاتك</Button>
     <Button onClick={()=>{setRecoveryDraft(null);setMessage('تم الاحتفاظ بالنسخة الحالية.')}}>استخدام النسخة الحالية</Button>
    </Space>}/>:null}
   <Typography.Text>الحالة {data.state==='submitted'?'قيد المراجعة':data.state==='published'?'منشور':'مسودة'}</Typography.Text>
   {data.state==='published'&&data.publishedRevision===null?<Alert type="info" showIcon title="المظهر العام لجميع المتاجر هو المنشور حالياً."/>:null}
   <Space orientation="vertical" size="small">
    <label htmlFor="store-appearance-template"><Typography.Text strong>القالب</Typography.Text></label>
    <Select id="store-appearance-template" aria-label="القالب" value={draft.template} disabled={locked}
     style={{minWidth:180}} onChange={template=>setDraft({...draft,template})}
     options={[{value:'classic',label:'تقليدي'},{value:'featured',label:'بارز'}]}/>
   </Space>
   <Typography.Text strong>ترتيب الأقسام الاختيارية</Typography.Text>
   <output aria-live="polite" style={{position:'absolute',width:1,height:1,overflow:'hidden',clipPath:'inset(50%)'}}>{reorderAnnouncement}</output>
   {(()=>{const sections=storeSections(draft);return sections.map((section,index)=>{
    const label=section==='campaigns'?'العروض المروّجة':'حزم المتجر';
    const short=section==='campaigns'?'العروض':'الحزم';
    const move=(offset:-1|1)=>{
     const next=moveStoreSection(draft,section,offset);
     setDraft(next);
     const pos=storeSections(next).indexOf(section)+1;
     setReorderAnnouncement(`أصبح قسم ${label} في الموضع ${pos} من ${sections.length}`);
    };
    return <Space key={section} wrap>
     <Typography.Text>{label}</Typography.Text>
     <Button disabled={locked||index===0} onClick={()=>move(-1)}>تقديم {short}</Button>
     <Button disabled={locked||index===sections.length-1} onClick={()=>move(1)}>تأخير {short}</Button>
    </Space>;
   });})()}
   <AccentField id="store-appearance-hex" value={draft.accent} valid={valid} disabled={locked}
    onChange={accent=>setDraft({...draft,accent})}/>
   {!valid?<Alert type="error" showIcon title="أدخل لونًا بصيغة HEX صحيحة."/>:null}
   {valid?<ApplicationPreview app="customer" value={{accent:defaultApplicationAccent}} store={draft} publishedStore={published} storeId={id} storeName={name}/>:null}
   <Space wrap align="center">
    <Button disabled={locked||!valid} onClick={()=>void change('save')}>حفظ المسودة</Button>
    <Button disabled={locked||data.state!=='submitted'||dirty} onClick={()=>void change('publish')}>نشر المظهر المراجع</Button>
    <Button disabled={locked||data.state!=='submitted'||dirty} onClick={()=>void change('return')}>إعادة للمسودة</Button>
    {data.state==='submitted'&&dirty?<Typography.Text type="secondary">احفظ المسودة أولًا قبل النشر.</Typography.Text>:null}
   </Space>
   {data.history.length?<Space wrap align="end">
    <Space orientation="vertical" size="small">
     <label htmlFor="store-appearance-restore"><Typography.Text strong>الإصدار السابق</Typography.Text></label>
     <Select id="store-appearance-restore" aria-label="الإصدار السابق" placeholder="اختر إصداراً" value={restore} onChange={setRestore} disabled={locked}
      style={{minWidth:180}} options={data.history.map(v=>({value:v,label:`إصدار ${v}`}))}/>
    </Space>
    <Button disabled={locked||!restore||dirty} onClick={()=>void change('restore')}>استرجاع الإصدار</Button>
   </Space>:null}
  </>:null}
  <Button disabled={busy} onClick={reloadCurrent}>إعادة التحميل</Button>
 </Space></Card>
 <StoreMediaEditor client={client} session={session} id={id} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
 </>;
}
