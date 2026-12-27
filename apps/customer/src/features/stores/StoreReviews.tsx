import {useEffect,useRef,useState} from 'react';
import {ServiceError,type CustomerStoreReview,type PublicStoreReview,type Session,validDraftText} from '@bthwani/api-client';
import {Banner,Body,Button,EmptyState,Field,SkeletonCard,Stack} from '@bthwani/ui-expo/components';
import {useProductDateTime} from '@bthwani/ui-expo/date-time';
import type { ProductClient as Client } from '@bthwani/api-client';

function validReview(v:string){return !!v&&Array.from(v).length<=500&&validDraftText(v)}

export function StoreReviewList({client,id}:{client:Client;id:number}){
 const date=useProductDateTime();
 const [open,setOpen]=useState(false),[before,setBefore]=useState<number>(),[back,setBack]=useState<(number|undefined)[]>([]);
 const [page,setPage]=useState<{items:PublicStoreReview[];more:boolean}>();
 const [error,setError]=useState(false),[version,setVersion]=useState(0);
 useEffect(()=>{
  if(!open)return;
  void version;let live=true;setPage(undefined);setError(false);
  void client.publicStoreReviews(id,before).then(p=>{if(live)setPage(p)}).catch(()=>{if(live)setError(true)});
  return ()=>{live=false};
 },[client,id,open,before,version]);
 return <Stack gap="xs">
  <Button variant="ghost" expanded={open} onPress={()=>{setOpen(v=>!v);setBefore(undefined);setBack([])}}>{open?'إغلاق مراجعات المتجر':'مراجعات المتجر'}</Button>
  {open?<>{error?<><Banner tone="warning" role="alert">تعذّر تحميل المراجعات.</Banner><Button onPress={()=>setVersion(v=>v+1)}>إعادة المحاولة</Button></>:
   !page?<Stack gap="xs"><Body role="status" color="muted">جارٍ التحميل…</Body><SkeletonCard lines={2}/></Stack>:!page.items.length?<EmptyState role="status" title="لا توجد مراجعات منشورة بعد."/>:
   page.items.map(v=><Stack key={v.id} gap="xs" padding="sm" background="surface" radius="card">
    <Body emphasis="strong">{v.score} من 5 · {date(v.publishedAt)}</Body><Body>{v.body}</Body>
   </Stack>)}
   {back.length?<Button variant="ghost" onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>المراجعات الأحدث</Button>:null}
   {page?.more?<Button variant="ghost" onPress={()=>{setBack(v=>[...v,before]);setBefore(page.items.at(-1)?.id)}}>المراجعات الأقدم</Button>:null}
  </>:null}
 </Stack>;
}

export function CustomerReviewPanel({client,session,id}:{client:Client;session:Session;id:number}){
 const [review,setReview]=useState<CustomerStoreReview>(),[body,setBody]=useState('');
 const [confirm,setConfirm]=useState(false),[uncertain,setUncertain]=useState(false),[busy,setBusy]=useState(false);
 const [error,setError]=useState(''),[version,setVersion]=useState(0);
 const writing=useRef(false);
 useEffect(()=>{
  void version;let live=true;
  void client.customerStoreReview(session,id).then(v=>{if(live)setReview(v)}).catch(()=>{if(live)setError('تعذّر تحميل مراجعتك.')});
  return ()=>{live=false};
 },[client,session,id,version]);
 async function submit(){
  const text=body.trim();if(writing.current||!validReview(text))return;
  writing.current=true;setBusy(true);setError('');
  try{
   const v=await client.customerStoreReview(session,id,text);setReview(v);setUncertain(false);setConfirm(false);
  }catch(e){
   if(e instanceof ServiceError&&[400,401,403,404,409].includes(e.status)){
    setUncertain(false);setConfirm(false);setError('تعذّر إرسال المراجعة. حدّث حالتها.');setVersion(v=>v+1);
   }else{setUncertain(true);setError('لم يتأكد الإرسال. أعد محاولة المراجعة نفسها.')}
  }finally{writing.current=false;setBusy(false)}
 }
 return <Stack gap="sm" padding="md" background="surface" radius="card">
  <Body emphasis="strong">مراجعتك النصية للمتجر</Body>
  {error?<Body role="alert">{error}</Body>:null}
  {!review?<Button variant="ghost" onPress={()=>{setError('');setVersion(v=>v+1)}}>تحديث المراجعة</Button>:
   review.state!=='none'?<>
    <Body role="status">{review.state==='pending'?'بانتظار مراجعة المشغل':review.state==='published'?'نُشرت المراجعة':'لم تُنشر المراجعة'}</Body>
    <Body>{review.body}</Body>
   </>:confirm?<>
    <Body>ستظهر هذه المراجعة للزوار بعد موافقة المشغل. لا تضف بيانات شخصية. لا يمكن تعديلها بعد الإرسال.</Body>
    <Body>{body}</Body>
    <Button disabled={busy} onPress={()=>void submit()}>{uncertain?'إعادة محاولة المراجعة':'تأكيد إرسال المراجعة'}</Button>
    {!uncertain?<Button variant="ghost" disabled={busy} onPress={()=>setConfirm(false)}>رجوع</Button>:null}
   </>:<>
    <Field label="نص المراجعة" value={body} onChangeText={setBody} disabled={busy}/>
    <Button disabled={!validReview(body.trim())} onPress={()=>setConfirm(true)}>مراجعة النص قبل الإرسال</Button>
   </>}
 </Stack>;
}
