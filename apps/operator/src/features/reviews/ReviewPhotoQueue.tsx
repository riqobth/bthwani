import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Input,Space,Typography} from 'antd';
import {isDefiniteWriteRejection,validDraftText,type ProductClient as Client,type Session,type OperatorReviewPhotoCommand} from '@bthwani/api-client';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Props={client:Client;session:Session;onUnauthorized:()=>void;onForbidden:()=>void};
type Item={cursor:number;reviewId:number;kind:'store'|'product';label:string;body:string;revision:string;textRevision:string};
export function ReviewPhotoQueue({client,session,onUnauthorized,onForbidden,refresh,kind,onPendingChange}:Props&{refresh:number;kind:'store'|'product'|'takedown';onPendingChange:(pending:boolean)=>void}){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [page,setPage]=useState<{items:Item[];more:boolean}>(),[before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]),[version,setVersion]=useState(0),[error,setError]=useState('');
 const locked=useRef<number|undefined>(undefined),[active,setActive]=useState<number>();
 function pending(cursor:number,value:boolean){
  if(value&&locked.current!==undefined&&locked.current!==cursor)return false;
  locked.current=value?cursor:undefined;setActive(locked.current);onPendingChange(value);return true;
 }
 useEffect(()=>{
  void version;void refresh;let live=true;setPage(undefined);setError('');
  const request=kind==='takedown'?client.reviewPhotoTakedowns(session,before).then(v=>({
   more:v.more,items:v.items.map(p=>({...p,label:p.title,body:p.kind==='store'?'مراجعة متجر منشورة':'صورة تقييم منتج منشورة'}))
  })):kind==='store'?client.reviewPhotoQueue(session,before).then(v=>({
   more:v.more,items:v.items.map(p=>({...p,cursor:p.reviewId,kind:'store' as const,label:'متجر '+p.storeId}))
  })):client.productReviewPhotoQueue(session,before).then(v=>({
   more:v.more,items:v.items.map(p=>({...p,cursor:p.reviewId,kind:'product' as const,label:p.title,body:'تقييم '+p.score+' من 5'}))
  }));
  void request.then(v=>{if(live)setPage(v)}).catch(e=>{
   if(live){handle(e);setError('تعذّر تحميل صور المراجعات.')}
  });return ()=>{live=false};
 },[client,session,before,version,refresh,handle,kind]);
 return <Space orientation="vertical" style={{width:'100%'}}>
  <Button disabled={active!==undefined} onClick={()=>setVersion(v=>v+1)}>تحديث صور المراجعات</Button>
  {error?<Alert type="error" title={error}/>:null}
  {page?.items.length===0?<Typography.Text>لا توجد صور بانتظار القرار.</Typography.Text>:null}
  {page?.items.map(item=><PhotoDecision kind={item.kind} key={item.cursor+':'+item.revision} item={item} takedown={kind==='takedown'} client={client} session={session}
   disabled={active!==undefined&&active!==item.cursor} onPending={value=>pending(item.cursor,value)}
   onError={handle} onDone={()=>setVersion(v=>v+1)}/>)}
  <Space>{back.length?<Button disabled={active!==undefined} onClick={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>الأحدث</Button>:null}
   {page?.more?<Button disabled={active!==undefined} onClick={()=>{setBack(v=>[...v,before]);setBefore(page.items.at(-1)?.cursor)}}>الأقدم</Button>:null}</Space>
 </Space>;
}
function PhotoDecision({item,client,session,onError,onDone,kind,takedown,disabled,onPending}:{item:Item;kind:'store'|'product';takedown:boolean;disabled:boolean;onPending:(value:boolean)=>boolean;client:Client;session:Session;onError:(e:unknown)=>void;onDone:()=>void}){
 const [image,setImage]=useState<string>(),[note,setNote]=useState(''),[error,setError]=useState('');
 const [busy,setBusy]=useState(false),[intent,setIntent]=useState<OperatorReviewPhotoCommand>();
 const writing=useRef(false);
 const valid=!!note.trim()&&Array.from(note.trim()).length<=500&&validDraftText(note.trim());
 async function preview(){
  if(busy)return;setBusy(true);setError('');
  try{setImage(await (kind==='store'?client.reviewPhotoImage(session,'operator',item.reviewId,takedown?'published':'candidate',item.revision):client.operatorProductReviewPhotoImage(session,item.reviewId,item.revision,takedown?'published':'candidate')))}
  catch(e){onError(e);setError('تعذّر عرض الصورة. حدّث القائمة.')}
  finally{setBusy(false)}
 }
 async function decide(action:'approve'|'reject'|'remove'){
  if(writing.current||disabled||!image||!valid||!onPending(true))return;
  const command=intent??{action,requestId:crypto.randomUUID(),revision:item.revision,textRevision:item.textRevision,note:note.trim()};
  writing.current=true;setBusy(true);setIntent(command);setError('');
  try{await (kind==='store'?client.operatorReviewPhoto(session,item.reviewId,command):client.operatorProductReviewPhoto(session,item.reviewId,command));onPending(false);onDone()}
  catch(e){if(isDefiniteWriteRejection(e)){onPending(false);onError(e);setIntent(undefined);setError('تغيّرت الصورة أو المراجعة. حدّث القائمة.')}
   else setError('لم يتأكد القرار. أعد محاولة القرار نفسه.')}
  finally{writing.current=false;setBusy(false)}
 }
 return <Card size="small" title={item.label} data-testid={'review-photo-'+kind+'-'+item.reviewId}><Space orientation="vertical" style={{width:'100%'}}>
  <Typography.Text>{item.body}</Typography.Text>
  {image?<img alt={takedown?"صورة المراجعة المنشورة":"صورة المراجعة المعلقة"} src={'data:image/jpeg;base64,'+image} style={{maxWidth:'100%',maxHeight:240,objectFit:'contain'}}/>:
   <Button disabled={busy} onClick={()=>void preview()}>عرض الصورة للمراجعة</Button>}
  {image?<><label htmlFor={'photo-note-'+item.reviewId}>سبب القرار الداخلي</label>
   <Input id={'photo-note-'+item.reviewId} value={note} disabled={busy||!!intent} onChange={e=>setNote(e.target.value)}/>
   {intent?<Button disabled={busy||disabled} onClick={()=>void decide(intent.action)}>إعادة محاولة القرار</Button>:
    takedown?<Button danger disabled={busy||disabled||!valid} onClick={()=>void decide('remove')}>إزالة الصورة المنشورة</Button>:
     <Space><Button type="primary" disabled={busy||disabled||!valid} onClick={()=>void decide('approve')}>نشر الصورة</Button>
      <Button danger disabled={busy||disabled||!valid} onClick={()=>void decide('reject')}>رفض الصورة</Button></Space>}</>:null}
  {error?<Typography.Text role="alert">{error}</Typography.Text>:null}
 </Space></Card>;
}
