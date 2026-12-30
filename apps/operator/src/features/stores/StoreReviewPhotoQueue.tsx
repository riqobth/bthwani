import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Input,Space,Typography} from 'antd';
import {isDefiniteWriteRejection,validDraftText,type ProductClient as Client,type Session,type OperatorReviewPhotoCommand,type ReviewPhotoQueueItem} from '@bthwani/api-client';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Props={client:Client;session:Session;onUnauthorized:()=>void;onForbidden:()=>void};
export function StoreReviewPhotoQueue({client,session,onUnauthorized,onForbidden,refresh}:Props&{refresh:number}){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [page,setPage]=useState<{items:ReviewPhotoQueueItem[];more:boolean}>(),[before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]),[version,setVersion]=useState(0),[error,setError]=useState('');
 useEffect(()=>{
  void version;void refresh;let live=true;setPage(undefined);setError('');
  void client.reviewPhotoQueue(session,before).then(v=>{if(live)setPage(v)}).catch(e=>{
   if(live){handle(e);setError('تعذّر تحميل صور المراجعات.')}
  });return ()=>{live=false};
 },[client,session,before,version,refresh,handle]);
 return <Space orientation="vertical" style={{width:'100%'}}>
  <Button onClick={()=>setVersion(v=>v+1)}>تحديث صور المراجعات</Button>
  {error?<Alert type="error" title={error}/>:null}
  {page?.items.length===0?<Typography.Text>لا توجد صور بانتظار القرار.</Typography.Text>:null}
  {page?.items.map(item=><PhotoDecision key={item.reviewId+':'+item.revision} item={item} client={client} session={session}
   onError={handle} onDone={()=>setVersion(v=>v+1)}/>)}
  <Space>{back.length?<Button onClick={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الأحدث</Button>:null}
   {page?.more?<Button onClick={()=>{setBack(v=>[...v,before]);setBefore(page.items.at(-1)?.reviewId)}}>الأقدم</Button>:null}</Space>
 </Space>;
}
function PhotoDecision({item,client,session,onError,onDone}:{item:ReviewPhotoQueueItem;client:Client;session:Session;onError:(e:unknown)=>void;onDone:()=>void}){
 const [image,setImage]=useState<string>(),[note,setNote]=useState(''),[error,setError]=useState('');
 const [busy,setBusy]=useState(false),[intent,setIntent]=useState<OperatorReviewPhotoCommand>();
 const writing=useRef(false);
 const valid=!!note.trim()&&Array.from(note.trim()).length<=500&&validDraftText(note.trim());
 async function preview(){
  if(busy)return;setBusy(true);setError('');
  try{setImage(await client.reviewPhotoImage(session,'operator',item.reviewId,'candidate'))}
  catch(e){onError(e);setError('تعذّر عرض الصورة. حدّث القائمة.')}
  finally{setBusy(false)}
 }
 async function decide(action:'approve'|'reject'){
  if(writing.current||!image||!valid)return;
  const command=intent??{action,requestId:crypto.randomUUID(),revision:item.revision,textRevision:item.textRevision,note:note.trim()};
  writing.current=true;setBusy(true);setIntent(command);setError('');
  try{await client.operatorReviewPhoto(session,item.reviewId,command);onDone()}
  catch(e){if(isDefiniteWriteRejection(e)){onError(e);setIntent(undefined);setError('تغيّرت الصورة أو المراجعة. حدّث القائمة.')}
   else setError('لم يتأكد القرار. أعد محاولة القرار نفسه.')}
  finally{writing.current=false;setBusy(false)}
 }
 return <Card size="small" title={'متجر '+item.storeId}><Space orientation="vertical" style={{width:'100%'}}>
  <Typography.Text>{item.body}</Typography.Text>
  {image?<img alt="صورة المراجعة المعلقة" src={'data:image/jpeg;base64,'+image} style={{maxWidth:'100%',maxHeight:240,objectFit:'contain'}}/>:
   <Button disabled={busy} onClick={()=>void preview()}>عرض الصورة للمراجعة</Button>}
  {image?<><label htmlFor={'photo-note-'+item.reviewId}>سبب القرار الداخلي</label>
   <Input id={'photo-note-'+item.reviewId} value={note} disabled={busy||!!intent} onChange={e=>setNote(e.target.value)}/>
   {intent?<Button disabled={busy} onClick={()=>void decide(intent.action as 'approve'|'reject')}>إعادة محاولة القرار</Button>:
    <Space><Button type="primary" disabled={busy||!valid} onClick={()=>void decide('approve')}>نشر الصورة</Button>
     <Button danger disabled={busy||!valid} onClick={()=>void decide('reject')}>رفض الصورة</Button></Space>}</>:null}
  {error?<Typography.Text role="alert">{error}</Typography.Text>:null}
 </Space></Card>;
}
