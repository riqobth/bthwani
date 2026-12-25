import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Input,Space,Typography} from 'antd';
import {ServiceError,validDraftText,type OperatorStoreReview,type productClient,type Session} from '@bthwani/api-client';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Client=ReturnType<typeof productClient>;
type Decision='published'|'rejected';
type Props={client:Client;session:Session;onUnauthorized:()=>void;onForbidden:()=>void};
export function StoreReviewModeration({client,session,onUnauthorized,onForbidden}:Props){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [page,setPage]=useState<{items:OperatorStoreReview[];more:boolean}>();
 const [before,setBefore]=useState<number>(),[back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const seq=useRef(0);
 useEffect(()=>{
  void version;const n=++seq.current;setPage(undefined);setError('');
  void client.operatorStoreReviews(session,before).then(p=>{if(seq.current===n)setPage(p)}).catch(e=>{
   if(seq.current!==n)return;
   if(e instanceof ServiceError&&(e.status===401||e.status===403)){
    handleScopedError(e);
    if(e.status===403)setError('لا تتوفر صلاحية عرض تقييمات المتاجر لهذا الحساب.');
   }
   else setError('تعذّر تحميل تقييمات المتاجر.');
  });
  return ()=>{seq.current++};
 },[client,session,before,version,handleScopedError]);
 return <Card title="تقييمات المتاجر"><Space orientation="vertical" style={{width:'100%'}}>
  <Button onClick={()=>setVersion(v=>v+1)}>تحديث المراجعات</Button>
  {error?<Alert type="error" title={error}/>:null}
  {notice?<Typography.Text role="status">{notice}</Typography.Text>:null}
  {page?.items.length===0?<Typography.Text>لا توجد مراجعات بانتظار القرار.</Typography.Text>:null}
  {page?.items.map(v=><ReviewDecision key={v.id} review={v} client={client} session={session}
   onDone={()=>{setNotice('سُجّل قرار المراجعة.');setVersion(n=>n+1)}} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>)}
  <Space>
   {back.length?<Button onClick={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الأحدث</Button>:null}
   {page?.more?<Button onClick={()=>{setBack(v=>[...v,before]);setBefore(page.items.at(-1)?.id)}}>الأقدم</Button>:null}
  </Space>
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
  try{await client.decideStoreReview(session,review.id,intent.decision,intent.note);onDone()}
  catch(e){
   if(e instanceof ServiceError&&[400,401,403,404,409].includes(e.status)){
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
