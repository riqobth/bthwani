import {useEffect,useRef,useState} from 'react';
import {isDefiniteWriteRejection,validDraftText,type MerchantStoreReview,type productClient,type Session} from '@bthwani/api-client';
import {Banner,Body,Button,Field,SectionTitle,Stack} from '@bthwani/ui/components';

type Client=ReturnType<typeof productClient>;
export function StoreReviewsPanel({client,session,storeId,busy}:{client:Client;session:Session;storeId:number;busy:boolean}){
 const [open,setOpen]=useState(false),[before,setBefore]=useState<number>(),[back,setBack]=useState<(number|undefined)[]>([]);
 const [page,setPage]=useState<{items:MerchantStoreReview[];more:boolean}>(),[error,setError]=useState(''),[version,setVersion]=useState(0);
 useEffect(()=>{
  if(!open)return;
  void version;let live=true;setPage(undefined);setError('');
  void client.merchantStoreReviews(session,storeId,before).then(p=>{if(live)setPage(p)}).catch(()=>{if(live)setError('تعذّر تحميل مراجعات المتجر.')});
  return ()=>{live=false};
 },[client,session,storeId,before,open,version]);
 return <Stack gap="md">
  <Button variant="ghost" disabled={busy} expanded={open} onPress={()=>{setOpen(v=>!v);setBefore(undefined);setBack([])}}>{open?'إغلاق مراجعات المتجر':'مراجعات المتجر'}</Button>
  {open?<><SectionTitle>مراجعات المتجر</SectionTitle>
   {error?<Banner tone="warning">{error}</Banner>:null}
   <Button variant="ghost" onPress={()=>setVersion(v=>v+1)}>تحديث المراجعات</Button>
   {page?.items.length===0?<Body>لا توجد مراجعات منشورة.</Body>:null}
   {page?.items.map(v=><ReviewResponse key={v.id+':'+v.revision+':'+String(v.reply)+':'+v.reported} client={client} session={session} storeId={storeId} review={v} onDone={()=>setVersion(n=>n+1)}/>)}
   {back.length?<Button variant="ghost" onPress={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الأحدث</Button>:null}
   {page?.more?<Button variant="ghost" onPress={()=>{setBack(v=>[...v,before]);setBefore(page.items.at(-1)?.id)}}>الأقدم</Button>:null}
  </>:null}
 </Stack>;
}
function ReviewResponse({client,session,storeId,review,onDone}:{client:Client;session:Session;storeId:number;review:MerchantStoreReview;onDone:()=>void}){
 const [action,setAction]=useState<'reply'|'report'>(),[body,setBody]=useState(''),[confirm,setConfirm]=useState(false);
 const [busy,setBusy]=useState(false),[uncertain,setUncertain]=useState(false),[error,setError]=useState('');
 const writing=useRef(false);
 const valid=!!body.trim()&&Array.from(body.trim()).length<=500&&validDraftText(body.trim());
 async function submit(){
  if(!action||!valid||writing.current)return;
  writing.current=true;setBusy(true);setError('');
  try{await client.respondMerchantStoreReview(session,storeId,review.id,review.revision,body.trim(),action);onDone()}
  catch(e){
   if(isDefiniteWriteRejection(e)){setConfirm(false);setUncertain(false);setError('تغيّرت المراجعة أو تعذّر الحفظ. حدّث القائمة.')}
   else{setUncertain(true);setError('لم تتأكد النتيجة. أعد محاولة الإرسال نفسه.')}
  }finally{writing.current=false;setBusy(false)}
 }
 return <Stack gap="sm" padding="md" background="surface" radius="card">
  <Body emphasis="strong">{review.score} من 5</Body><Body>{review.body}</Body>
  {review.reply?<Body>{'رد المتجر: '+review.reply}</Body>:null}
  {review.reported?<Body>أُرسل البلاغ للمشغل.</Body>:null}
  {action?<>
   <Field label={action==='reply'?'رد المتجر المنشور':'سبب البلاغ للمشغل'} value={body} onChangeText={setBody} disabled={confirm||busy}/>
   {confirm?<><Body>{action==='reply'?'سيظهر الرد للعميل.':'سيصل البلاغ إلى المشغل للمراجعة.'}</Body>
    <Button disabled={busy} onPress={()=>void submit()}>{uncertain?'إعادة محاولة الإرسال':'تأكيد الإرسال'}</Button>
    {!uncertain?<Button variant="ghost" onPress={()=>setConfirm(false)}>رجوع</Button>:null}</>:
    <><Button disabled={!valid} onPress={()=>setConfirm(true)}>مراجعة الإرسال</Button>
     <Button variant="ghost" onPress={()=>{setAction(undefined);setBody('');setError('')}}>إلغاء</Button></>}
  </>:<>
   {!review.reply?<Button variant="ghost" onPress={()=>setAction('reply')}>الرد على المراجعة</Button>:null}
   {!review.reported?<Button variant="ghost" onPress={()=>setAction('report')}>الإبلاغ عن المراجعة</Button>:null}
  </>}
  {error?<Banner tone="warning">{error}</Banner>:null}
 </Stack>;
}
