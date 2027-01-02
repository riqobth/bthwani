import {ReviewPhotoEditor} from '../reviews/ReviewPhotoEditor';
import {MediaImage} from '@bthwani/ui/media';
import {useEffect,useRef,useState} from 'react';
import {isDefiniteWriteRejection, type CustomerStoreReview,type PublicStoreReview,type Session,validDraftText} from '@bthwani/api-client';
import {Banner,Body,Button,EmptyState,Field,SkeletonCard,Stack} from '@bthwani/ui/components';
import {useProductDateTime} from '@bthwani/ui/date-time';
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
    {v.reply?<Body>{`رد المتجر: ${v.reply}`}</Body>:null}
    {v.hasPhoto?<PublicReviewPhoto client={client} id={v.id}/>:null}
   </Stack>)}
   {back.length?<Button compact variant="secondary" onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>المراجعات الأحدث</Button>:null}
   {page?.more?<Button compact variant="secondary" onPress={()=>{setBack(v=>[...v,before]);setBefore(page.items.at(-1)?.id)}}>المراجعات الأقدم</Button>:null}
  </>:null}
 </Stack>;
}

export function CustomerReviewPanel({client,session,id,onPendingChange}:{client:Client;session:Session;id:number;onPendingChange?:(pending:boolean)=>void}){
 const [review,setReview]=useState<CustomerStoreReview>(),[body,setBody]=useState('');
 const [editing,setEditing]=useState(false),[confirm,setConfirm]=useState(false);
 const [command,setCommand]=useState<{body:string;revision:string|null}>();
 const [busy,setBusy]=useState(false),[error,setError]=useState(''),[version,setVersion]=useState(0);
 const writing=useRef(false);
 const [photoPending,setPhotoPending]=useState(false),[withdrawPending,setWithdrawPending]=useState(false);
 function photoChanged(pending:boolean){setPhotoPending(pending);onPendingChange?.(pending)}
 function withdrawalChanged(pending:boolean){setWithdrawPending(pending);onPendingChange?.(pending)}
 useEffect(()=>{
  void version;let live=true;
  void client.customerStoreReview(session,id).then(v=>{if(live)setReview(v)}).catch(()=>{if(live)setError('تعذّر تحميل مراجعتك.')});
  return ()=>{live=false};
 },[client,session,id,version]);
 async function submit(){
  const intent=command??{body:body.trim(),revision:review?.revision??null};
  if(writing.current||!validReview(intent.body))return;
  writing.current=true;onPendingChange?.(true);setBusy(true);setCommand(intent);setError('');
  try{
   const v=intent.revision?await client.editCustomerStoreReview(session,id,intent.body,intent.revision):
    await client.customerStoreReview(session,id,intent.body);
   onPendingChange?.(false);setReview(v);setCommand(undefined);setConfirm(false);setEditing(false);
  }catch(e){
   if(isDefiniteWriteRejection(e)){
    onPendingChange?.(false);setCommand(undefined);setConfirm(false);setEditing(false);
    setError('تغيّرت المراجعة أو تعذّر حفظها. حدّث الحالة وراجع مسودتك.');setVersion(v=>v+1);
   }else setError('لم تتأكد النتيجة. أعد محاولة الإرسال نفسه.');
  }finally{writing.current=false;setBusy(false)}
 }
 const start=()=>{setBody(review?.body??'');setEditing(true);setConfirm(false);setError('')};
 return <Stack gap="sm" padding="md" background="surface" radius="card">
  <Body emphasis="strong">مراجعتك النصية للمتجر</Body>
  {error?<Body role="alert">{error}</Body>:null}
  {!review?<Button compact variant="secondary" onPress={()=>{setError('');setVersion(v=>v+1)}}>تحديث المراجعة</Button>:
   command||confirm?<>
    <Body>سيُرسل النص للمراجعة. يبقى النص المنشور ظاهرًا حتى اعتماد التعديل.</Body>
    <Body>{command?.body??body}</Body>
    <Button disabled={busy} onPress={()=>void submit()}>{command?'إعادة محاولة المراجعة':'تأكيد إرسال المراجعة'}</Button>
    {!command?<Button compact variant="secondary" disabled={busy} onPress={()=>setConfirm(false)}>رجوع</Button>:null}
   </>:editing||review.state==='none'?<>
    <Field label="نص المراجعة" value={body} onChangeText={setBody} disabled={busy}/>
    <Button disabled={!validReview(body.trim())||body.trim()===review.body} onPress={()=>setConfirm(true)}>مراجعة النص قبل الإرسال</Button>
    {editing?<Button compact variant="secondary" onPress={()=>setEditing(false)}>إلغاء التعديل</Button>:null}
   </>:<>
    <Body role="status">{review.state==='pending'?'بانتظار مراجعة المشغل':review.state==='published'?'نُشرت المراجعة':
     review.state==='withdrawn'?'سُحبت المراجعة':review.state==='removed'?'أزال المشغل المراجعة':'لم تُعتمد المراجعة'}</Body>
    <Body>{review.body}</Body>
    {!['withdrawn','removed'].includes(review.state)?<>
     <Button compact variant="secondary" disabled={photoPending||withdrawPending} onPress={start}>تعديل المراجعة</Button>
     {review.revision?<ReviewWithdrawal key={review.revision} client={client} session={session} id={id} revision={review.revision}
      disabled={photoPending} onPendingChange={withdrawalChanged} onDone={v=>setReview(v)} onRefresh={()=>setVersion(n=>n+1)}/>:null}
    </>:null}
   </>}
  {review&&['pending','published','rejected'].includes(review.state)?<ReviewPhotoEditor key={id+':'+review.revision} client={client} session={session} id={id} allowUpload={review.state!=='rejected'} disabled={editing||confirm||!!command||busy||withdrawPending} onPendingChange={photoChanged}/>:null}
 </Stack>;
}

function ReviewWithdrawal({client,session,id,revision,onDone,onRefresh,disabled,onPendingChange}:{
 client:Client;session:Session;id:number;revision:string;onDone:(v:CustomerStoreReview)=>void;onRefresh:()=>void;disabled:boolean;onPendingChange:(pending:boolean)=>void;
}){
 const [confirm,setConfirm]=useState(false),[busy,setBusy]=useState(false),[uncertain,setUncertain]=useState(false);
 const [error,setError]=useState('');
 async function withdraw(){
  if(disabled||busy)return;onPendingChange(true);setBusy(true);setError('');
  try{const result=await client.withdrawCustomerStoreReview(session,id,revision);onPendingChange(false);onDone(result);setConfirm(false);setUncertain(false)}
  catch(e){
   if(isDefiniteWriteRejection(e)){onPendingChange(false);setConfirm(false);setUncertain(false);setError('تغيّرت المراجعة. حدّث الحالة.');onRefresh()}
   else{setUncertain(true);setError('لم تتأكد النتيجة. أعد محاولة السحب نفسه.')}
  }finally{setBusy(false)}
 }
 return <Stack gap="xs">
  {error?<Body role="alert">{error}</Body>:null}
  {confirm?<><Body>سيختفي النص المنشور من المتجر.</Body>
   <Button disabled={disabled||busy} onPress={()=>void withdraw()}>{uncertain?'إعادة محاولة السحب':'تأكيد سحب المراجعة'}</Button>
   {!uncertain?<Button compact variant="secondary" disabled={busy} onPress={()=>setConfirm(false)}>رجوع</Button>:null}</>:
   <Button compact variant="secondary" disabled={disabled} onPress={()=>setConfirm(true)}>سحب المراجعة</Button>}
 </Stack>;
}

function PublicReviewPhoto({client,id}:{client:Client;id:number}){
 const [image,setImage]=useState<string>(),[busy,setBusy]=useState(false),[error,setError]=useState(false);
 async function open(){
  if(busy)return;setBusy(true);setError(false);
  try{setImage(await client.reviewPhotoImage(undefined,'public',id,'published'))}
  catch{setError(true)}finally{setBusy(false)}
 }
 return <Stack gap="xs">
  {image?<><MediaImage base64={image} label="صورة مرفقة بالمراجعة"/><Button compact variant="secondary" onPress={()=>setImage(undefined)}>إغلاق الصورة</Button></>:
   <Button compact variant="secondary" disabled={busy} onPress={()=>void open()}>عرض صورة المراجعة</Button>}
  {error?<Body role="alert">تعذّر عرض الصورة.</Body>:null}
 </Stack>;
}
