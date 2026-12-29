import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Input,Space,Typography} from 'antd';
import {isDefiniteWriteRejection,ServiceError,validOrderMessageBody,type CodDiscrepancyReview,type ProductClient,type Session} from '@bthwani/api-client';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Intent={requestId:string;expectedRevision:number;action:'refer_to_finance'|'finance_acknowledge';reason:string};

export function CodReferralPanel({client,session,id,onUnauthorized,onForbidden}:{
 client:ProductClient;session:Session;id:number;onUnauthorized:()=>void;onForbidden:()=>void;
}){
 const scope=client.context(session);
 const storageKey=scope?'bthwani.cod.referral.'+scope+'.'+id:undefined;
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [rows,setRows]=useState<CodDiscrepancyReview[]>();
 const [intent,setIntent]=useState<Intent>();
 const [reason,setReason]=useState('');
 const [notice,setNotice]=useState('');
 const [error,setError]=useState('');
 const [busy,setBusy]=useState(false);
 const [version,setVersion]=useState(0);
 const writing=useRef(false);
 useEffect(()=>{
  void version;
  let live=true;
  setRows(undefined);setError('');setIntent(undefined);setReason('');
  if(!storageKey){setError('تعذّر التحقق من نطاق الحساب.');return}
  try{
   const saved=sessionStorage.getItem(storageKey);
   if(saved){
    const v=JSON.parse(saved) as Intent;
    if(!v||typeof v.requestId!=='string'||!Number.isInteger(v.expectedRevision)||
     !((v.expectedRevision===0&&v.action==='refer_to_finance')||(v.expectedRevision===1&&v.action==='finance_acknowledge'))||
     typeof v.reason!=='string'||!validOrderMessageBody(v.reason))throw Error('Invalid pending referral');
    setIntent(v);setReason(v.reason);
   }
  }catch{setError('تعذّر قراءة المحاولة المحفوظة. تواصل مع الدعم قبل إعادة الإرسال.');return}
  void client.operatorCodDiscrepancyReviews(session,id).then(v=>{if(live)setRows(v)}).catch(e=>{
   if(!live)return;
   if(e instanceof ServiceError&&[401,403].includes(e.status))handle(e);
   setError('تعذّر تحميل سجل الإحالة.');
  });
  return ()=>{live=false};
 },[client,session,id,storageKey,version,handle]);
 async function save(){
  if(writing.current||!storageKey||!rows||(!intent&&rows.length>=2))return;
  const text=reason.trim();
  if(!intent&&!validOrderMessageBody(text))return;
  const command=intent??{requestId:crypto.randomUUID(),expectedRevision:rows.length,
   action:rows.length===0?'refer_to_finance' as const:'finance_acknowledge' as const,reason:text};
  writing.current=true;setBusy(true);setNotice('');setError('');
  try{
   // Persist before sending so an interrupted response can be retried verbatim.
   sessionStorage.setItem(storageKey,JSON.stringify(command));
   setIntent(command);
   await client.reviewCodDiscrepancy(session,id,command);
   sessionStorage.removeItem(storageKey);
   setIntent(undefined);setReason('');setNotice('سُجّلت المراجعة الداخلية. لم يتغير الرصيد أو الحجز.');
   setVersion(v=>v+1);
  }catch(e){
   if(isDefiniteWriteRejection(e)){
    try{sessionStorage.removeItem(storageKey)}catch{/* Preserve the attempt if storage is unavailable. */}
    setIntent(undefined);setReason('');setVersion(v=>v+1);
    if(e.status===401||e.status===403)handle(e);
    setError(e.status===409?'تغيّر سجل الإحالة. راجع الحالة المحدثة.':'تعذّر قبول الإحالة.');
   }else setError('لم تتأكد النتيجة. أعد محاولة الإجراء نفسه.');
  }finally{writing.current=false;setBusy(false)}
 }
 return <section aria-label={'إحالة فرق النقد للطلب '+id}>
  <Space orientation="vertical" style={{width:'100%'}}>
   <Typography.Title level={5}>{'مراجعة فرق النقد · #'+id}</Typography.Title>
   <Typography.Text type="secondary">الإحالة والإقرار يوثّقان تسليم الحالة للمراجعة المالية. يبقى الحجز قائمًا حتى تتوفر معالجة مالية معتمدة.</Typography.Text>
   {error?<Alert type="warning" title={error}/>:null}
   {notice?<Typography.Text role="status">{notice}</Typography.Text>:null}
   {!rows&&!error?<Typography.Text role="status">جارٍ تحميل السجل…</Typography.Text>:null}
   {rows?.map(r=><Typography.Text key={r.revision}>{r.action==='refer_to_finance'?'أُحيلت للمالية':'أقرّت المالية بالاستلام'} · {'مشغل #'+r.actorId} · {r.reason}</Typography.Text>)}
   {rows&&(rows.length<2||!!intent)?<>
    <label htmlFor={'cod-referral-reason-'+id}>{intent?'سبب المحاولة المحفوظة':rows.length===0?'سبب الإحالة':'ملاحظات استلام المالية'}</label>
    <Input.TextArea id={'cod-referral-reason-'+id} value={reason} disabled={busy||!!intent} maxLength={1000} onChange={e=>setReason(e.target.value)}/>
    <Button type="primary" loading={busy} disabled={!intent&&!validOrderMessageBody(reason.trim())} onClick={()=>void save()}>
     {intent?'إعادة محاولة الإجراء نفسه':rows.length===0?'إحالة للمالية':'تأكيد استلام المالية'}
    </Button>
   </>:null}
   <Button disabled={busy} onClick={()=>setVersion(v=>v+1)}>تحديث سجل الإحالة</Button>
  </Space>
 </section>;
}
