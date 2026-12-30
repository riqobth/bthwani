import {ReviewPhotoQueue} from '../reviews/ReviewPhotoQueue';
import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Input,Space,Typography} from 'antd';
import {isDefiniteWriteRejection, ServiceError,validDraftText,type OperatorStoreReview,type OperatorStoreReviewReport,type productClient,type Session} from '@bthwani/api-client';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Client=ReturnType<typeof productClient>;
type Decision='published'|'rejected';
type Props={client:Client;session:Session;onUnauthorized:()=>void;onForbidden:()=>void};
export function StoreReviewModeration({client,session,onUnauthorized,onForbidden}:Props){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [mode,setMode]=useState<'pending'|'published'|'reports'|'photos'|'productPhotos'|'takedowns'>('pending');
 const [page,setPage]=useState<{items:OperatorStoreReview[];more:boolean}>();
 const [before,setBefore]=useState<number>(),[back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const [photoPending,setPhotoPending]=useState(false);
 const seq=useRef(0);
 useEffect(()=>{
  void version;const n=++seq.current;setPage(undefined);setError('');
  if(mode==='reports'||mode==='photos'||mode==='productPhotos'||mode==='takedowns')return ()=>{seq.current++};
  void (mode==='pending'?client.operatorStoreReviews(session,before):client.publishedOperatorStoreReviews(session,before)).then(p=>{if(seq.current===n)setPage(p)}).catch(e=>{
   if(seq.current!==n)return;
   if(e instanceof ServiceError&&(e.status===401||e.status===403)){
    handleScopedError(e);
    if(e.status===403)setError('لا تتوفر صلاحية عرض تقييمات المتاجر لهذا الحساب.');
   }
   else setError('تعذّر تحميل تقييمات المتاجر.');
  });
  return ()=>{seq.current++};
 },[client,session,before,version,mode,handleScopedError]);
 return <Card title="تقييمات المتاجر"><Space orientation="vertical" style={{width:'100%'}}>
  <Space wrap>
   <Button disabled={photoPending} type={mode==='pending'?'primary':'default'} onClick={()=>{setMode('pending');setBefore(undefined);setBack([])}}>بانتظار القرار</Button>
   <Button disabled={photoPending} type={mode==='published'?'primary':'default'} onClick={()=>{setMode('published');setBefore(undefined);setBack([])}}>المراجعات المنشورة</Button>
   <Button disabled={photoPending} type={mode==='reports'?'primary':'default'} onClick={()=>{setMode('reports');setBefore(undefined);setBack([])}}>بلاغات المتاجر</Button>
   <Button disabled={photoPending} type={mode==='photos'?'primary':'default'} onClick={()=>{setMode('photos');setBefore(undefined);setBack([])}}>صور مراجعات المتاجر</Button>
   <Button disabled={photoPending} type={mode==='productPhotos'?'primary':'default'} onClick={()=>{setMode('productPhotos');setBefore(undefined);setBack([])}}>صور تقييمات المنتجات</Button>
   <Button disabled={photoPending} type={mode==='takedowns'?'primary':'default'} onClick={()=>{setMode('takedowns');setBefore(undefined);setBack([])}}>إزالة الصور المنشورة</Button>
   <Button disabled={photoPending} onClick={()=>setVersion(v=>v+1)}>تحديث المراجعات</Button>
  </Space>
  {mode==='photos'||mode==='productPhotos'||mode==='takedowns'?<ReviewPhotoQueue key={mode} kind={mode==='photos'?'store':mode==='productPhotos'?'product':'takedown'} refresh={version} client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden} onPendingChange={setPhotoPending}/>:null}
  {mode==='reports'?<ReportQueue client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden} version={version}/>:null}
  {error?<Alert type="error" title={error}/>:null}
  {notice?<Typography.Text role="status">{notice}</Typography.Text>:null}
  {(mode==='pending'||mode==='published')&&page?.items.length===0?<Typography.Text>{mode==='pending'?'لا توجد مراجعات بانتظار القرار.':'لا توجد مراجعات منشورة.'}</Typography.Text>:null}
  {mode==='published'?page?.items.map(v=><ReviewRemoval key={v.id} review={v} client={client} session={session} onDone={()=>{setNotice('أزيلت المراجعة.');setVersion(n=>n+1)}} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>):mode==='pending'?page?.items.map(v=><ReviewDecision key={v.id} review={v} client={client} session={session}
   onDone={()=>{setNotice('سُجّل قرار المراجعة.');setVersion(n=>n+1)}} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>):null}
  {mode==='pending'||mode==='published'?<Space>
   {back.length?<Button onClick={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الأحدث</Button>:null}
   {page?.more?<Button onClick={()=>{setBack(v=>[...v,before]);setBefore(page.items.at(-1)?.id)}}>الأقدم</Button>:null}
  </Space>:null}
 </Space></Card>;
}
function ReviewDecision({review,client,session,onDone,onUnauthorized,onForbidden}:Props & {review:OperatorStoreReview;onDone:()=>void}){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [note,setNote]=useState(''),[command,setCommand]=useState<{decision:Decision;note:string}>();
 const [busy,setBusy]=useState(false),[notice,setNotice]=useState('');
 const writing=useRef(false);
 const valid=!!note.trim()&&Array.from(note.trim()).length<=500&&validDraftText(note.trim());
 async function decide(decision:Decision){
  if(writing.current||(!command&&!valid))return;
  const intent=command??{decision,note:note.trim()};
  setCommand(intent);writing.current=true;setBusy(true);setNotice('');
  try{await client.decideStoreReview(session,review.id,intent.decision,intent.note,review.revision);onDone()}
  catch(e){
   if(isDefiniteWriteRejection(e)){
    setCommand(undefined);
    if(e.status===401||e.status===403){
     handleScopedError(e);
     setNotice(e.status===403?'لا تتوفر صلاحية مراجعة التقييمات لهذا الحساب.':'تعذّر تسجيل القرار. حدّث القائمة.');
    }else setNotice('تعذّر تسجيل القرار. حدّث القائمة.');
   }else setNotice('لم يتأكد القرار. أعد محاولة القرار نفسه.');
  }finally{writing.current=false;setBusy(false)}
 }
 return <Card size="small" title={'متجر '+review.storeId+' · '+review.score+' من 5'}><Space orientation="vertical" style={{width:'100%'}}>
  <Typography.Text>{review.body}</Typography.Text>
  <label htmlFor={'review-note-'+review.id}>سبب القرار الداخلي</label>
  <Input id={'review-note-'+review.id} value={note} disabled={busy||!!command} onChange={e=>setNote(e.target.value)}/>
  {notice?<Typography.Text role="status">{notice}</Typography.Text>:null}
  {command?<Button disabled={busy} onClick={()=>void decide(command.decision)}>إعادة محاولة القرار</Button>:
   <Space wrap><Button type="primary" disabled={busy||!valid} onClick={()=>void decide('published')}>نشر المراجعة</Button>
    <Button danger disabled={busy||!valid} onClick={()=>void decide('rejected')}>رفض المراجعة</Button></Space>}
 </Space></Card>;
}
function ReviewRemoval({review,client,session,onDone,onUnauthorized,onForbidden}:Props & {review:OperatorStoreReview;onDone:()=>void}){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [note,setNote]=useState(''),[confirm,setConfirm]=useState(false),[busy,setBusy]=useState(false);
 const [uncertain,setUncertain]=useState(false),[error,setError]=useState('');
 const writing=useRef(false);
 const valid=!!note.trim()&&Array.from(note.trim()).length<=500&&validDraftText(note.trim());
 async function remove(){
  if(writing.current||!valid)return;
  writing.current=true;setBusy(true);setError('');
  try{await client.removeOperatorStoreReview(session,review.id,review.revision,note.trim());onDone()}
  catch(e){
   if(isDefiniteWriteRejection(e)){if(e.status===401||e.status===403)handle(e);setUncertain(false);setConfirm(false);setError('تغيّرت المراجعة أو تعذّر القرار. حدّث القائمة.')}
   else{setUncertain(true);setError('لم تتأكد النتيجة. أعد محاولة الإزالة نفسها.')}
  }finally{writing.current=false;setBusy(false)}
 }
 return <Card size="small" title={'متجر '+review.storeId+' · '+review.score+' من 5'}><Space orientation="vertical" style={{width:'100%'}}>
  <Typography.Text>{review.body}</Typography.Text>
  {review.report?<Alert type="warning" title="بلاغ التاجر" description={review.report}/>:null}
  <label htmlFor={'remove-note-'+review.id}>سبب الإزالة الداخلي</label>
  <Input id={'remove-note-'+review.id} value={note} disabled={busy||confirm} onChange={e=>setNote(e.target.value)}/>
  {error?<Typography.Text role="status">{error}</Typography.Text>:null}
  {confirm?<><Typography.Text>ستُزال المراجعة المنشورة من المتجر.</Typography.Text>
   <Button danger disabled={busy} onClick={()=>void remove()}>{uncertain?'إعادة محاولة الإزالة':'تأكيد الإزالة'}</Button>
   {!uncertain?<Button disabled={busy} onClick={()=>setConfirm(false)}>رجوع</Button>:null}</>:
   <Button danger disabled={!valid} onClick={()=>setConfirm(true)}>مراجعة الإزالة</Button>}
 </Space></Card>;
}

function ReportQueue({client,session,onUnauthorized,onForbidden,version}:{version:number}&Props){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [page,setPage]=useState<{items:OperatorStoreReviewReport[];more:boolean}>();
 const [before,setBefore]=useState<number>(),[back,setBack]=useState<(number|undefined)[]>([]);
 const [refresh,setRefresh]=useState(0),[error,setError]=useState('');
 useEffect(()=>{
  void refresh;void version;let live=true;setPage(undefined);setError('');
  void client.operatorStoreReviewReports(session,before).then(v=>{if(live)setPage(v)}).catch(e=>{
   if(!live)return;if(e instanceof ServiceError&&(e.status===401||e.status===403))handle(e);
   setError('تعذّر تحميل بلاغات المتاجر.');
  });
  return ()=>{live=false};
 },[client,session,before,refresh,version,handle]);
 return <Space orientation="vertical" style={{width:'100%'}}>
  <Typography.Title level={5}>بلاغات مراجعات المتاجر</Typography.Title>
  <Button onClick={()=>setRefresh(v=>v+1)}>تحديث البلاغات</Button>
  {error?<Alert type="error" title={error}/>:null}
  {page?.items.length===0?<Typography.Text>لا توجد بلاغات.</Typography.Text>:null}
  {page?.items.map(report=><ReportResolution key={report.id} report={report} client={client} session={session}
   onUnauthorized={onUnauthorized} onForbidden={onForbidden} onDone={()=>setRefresh(v=>v+1)}/>)}
  <Space>{back.length?<Button onClick={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الأحدث</Button>:null}
   {page?.more?<Button onClick={()=>{setBack(v=>[...v,before]);setBefore(page.items.at(-1)?.id)}}>الأقدم</Button>:null}</Space>
 </Space>;
}
function ReportResolution({report,client,session,onDone,onUnauthorized,onForbidden}:Props & {report:OperatorStoreReviewReport;onDone:()=>void}){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [note,setNote]=useState(''),[intent,setIntent]=useState<string>(),[busy,setBusy]=useState(false),[error,setError]=useState('');
 const writing=useRef(false);
 const valid=!!note.trim()&&Array.from(note.trim()).length<=500&&validDraftText(note.trim());
 async function resolve(){
  const text=intent??note.trim();if(writing.current||!valid)return;
  writing.current=true;setBusy(true);setIntent(text);setError('');
  try{await client.resolveOperatorStoreReviewReport(session,report.id,text);onDone()}
  catch(e){
   if(isDefiniteWriteRejection(e)){
    if(e.status===401||e.status===403)handle(e);
    setIntent(undefined);setError('تعذّر تسجيل القرار. حدّث البلاغات قبل المحاولة.');
   }else setError('لم يتأكد القرار. أعد محاولة القرار نفسه.');
  }finally{writing.current=false;setBusy(false)}
 }
 return <Card size="small" title={'متجر '+report.storeId+' · '+report.score+' من 5'}><Space orientation="vertical" style={{width:'100%'}}>
  <Typography.Text>{report.body}</Typography.Text><Alert type="warning" title="بلاغ التاجر" description={report.report}/>
  {report.resolution!==null?<Typography.Text>تمت المراجعة · {report.resolution}</Typography.Text>:<>
   <label htmlFor={'report-note-'+report.id}>نتيجة مراجعة البلاغ</label>
   <Input id={'report-note-'+report.id} value={note} disabled={!!intent||busy} onChange={e=>setNote(e.target.value)}/>
   <Button disabled={busy||!valid} onClick={()=>void resolve()}>{intent?'إعادة محاولة تسجيل النتيجة':'تسجيل مراجعة البلاغ'}</Button>
  </>}
  {error?<Typography.Text role="status">{error}</Typography.Text>:null}
 </Space></Card>;
}
