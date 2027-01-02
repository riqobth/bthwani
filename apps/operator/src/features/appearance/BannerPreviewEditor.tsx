import {useEffect,useState} from 'react';
import {Alert,Button,Card,Input,Popconfirm,Select,Space,Typography} from 'antd';
import {ServiceError,type MerchandisingBanner,type productClient,type Session} from '@bthwani/api-client';
import type {PreviewBanner} from '@bthwani/ui/shared/appearance-preview';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

export function BannerPreviewEditor({client,session,onChange,onUnauthorized,onForbidden}:{
 client:ReturnType<typeof productClient>;session:Session;onChange:(value:PreviewBanner|undefined)=>void;
 onUnauthorized:()=>void;onForbidden:()=>void;
}){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [rows,setRows]=useState<MerchandisingBanner[]>([]);
 const [selected,setSelected]=useState<number>();
 const [draft,setDraft]=useState<PreviewBanner>();
 const [message,setMessage]=useState('');
 const [busy,setBusy]=useState(false);
 const [reload,setReload]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: reload explicitly retries the read.
 useEffect(()=>{
  let live=true;
  void client.operatorBanners(session).then(v=>{if(live)setRows(v)},e=>{
   if(!live)return;
   if(e instanceof ServiceError&&(e.status===401||e.status===403)){
    setRows([]);setDraft(undefined);onChange(undefined);
    handleScopedError(e);
    if(e.status===403)setMessage('لا تتوفر صلاحية عرض اللافتات لهذا الحساب.');
   }
   else setMessage('تعذر تحميل اللافتات.');
  });
  return ()=>{live=false};
 },[client,session,reload,onChange,handleScopedError]);
 function choose(id:number){
  setSelected(id);const row=rows.find(r=>r.id===id);
  const value=row?{id:row.id,title:row.title,subtitle:row.subtitle,ctaLabel:row.ctaLabel,tone:row.tone,placement:row.placement,destination:row.destination}:undefined;
  setDraft(value);onChange(value);setMessage('');
 }
 function edit(value:PreviewBanner){setDraft(value);onChange(value)}
 async function publish(){
  const row=rows.find(r=>r.id===selected);
  if(!row||!draft?.title.trim()||busy)return;
  setBusy(true);setMessage('');
  try{
   const next=await client.updateOperatorBanner(session,row.id,{revision:row.revision,title:draft.title,subtitle:draft.subtitle,ctaLabel:draft.ctaLabel,tone:draft.tone,placement:draft.placement,destination:draft.destination,status:'published',sortOrder:row.sortOrder});
   setRows(current=>current.map(r=>r.id===next.id?next:r));setMessage('نُشرت اللافتة.');
  }catch(e){
   if(e instanceof ServiceError&&(e.status===401||e.status===403)){
    handleScopedError(e);
    if(e.status===403)setMessage('لا تتوفر صلاحية نشر اللافتات لهذا الحساب.');
   }
   else setMessage('تعذر تأكيد النشر. أعد تحميل اللافتات للتحقق.');
  }finally{setBusy(false)}
 }
 return <Card title="معاينة لافتة العميل"><Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <Typography.Text type="secondary">اختر لافتة موجودة لمعاينتها على الشاشة الرئيسية. إنشاء اللافتات وإدارتها متاح من لافتات الواجهة.</Typography.Text>
  {message?<Alert type="info" title={message}/>:null}
  <Select aria-label="اللافتة" allowClear value={selected} placeholder="اختر لافتة" style={{width:'100%'}}
   options={rows.filter(r=>r.placement==='discovery'&&r.status!=='archived').map(r=>({value:r.id,label:r.title}))}
   onChange={v=>{if(v===undefined){setSelected(undefined);setDraft(undefined);onChange(undefined)}else choose(v)}}/>
  {draft?<>
   <Input aria-label="عنوان اللافتة" maxLength={120} value={draft.title} onChange={e=>edit({...draft,title:e.target.value})}/>
   <Input aria-label="وصف اللافتة" maxLength={240} value={draft.subtitle} onChange={e=>edit({...draft,subtitle:e.target.value})}/>
   <Input aria-label="نص الزر" maxLength={48} value={draft.ctaLabel} onChange={e=>edit({...draft,ctaLabel:e.target.value})}/>
   <Select aria-label="نمط اللافتة" value={draft.tone} options={[
    {value:'accent',label:'أساسي'},{value:'highlight',label:'مميز'},{value:'success',label:'إيجابي'},{value:'info',label:'معلوماتي'},
   ]} onChange={tone=>edit({...draft,tone})}/>
   <Popconfirm title="نشر تعديلات هذه اللافتة الآن؟" onConfirm={()=>void publish()}>
    <Button type="primary" disabled={!draft.title.trim()} loading={busy}>نشر اللافتة</Button>
   </Popconfirm>
  </>:null}
  <Button disabled={busy} onClick={()=>{setSelected(undefined);setDraft(undefined);onChange(undefined);setReload(n=>n+1)}}>إعادة تحميل اللافتات</Button>
 </Space></Card>;
}
