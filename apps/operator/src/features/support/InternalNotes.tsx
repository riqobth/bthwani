import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Input,Space,Typography} from 'antd';
import {MessageValidation} from './MessageValidation';
import {ServiceError,validOrderMessageBody,type productClient,type Session,type SupportNotePage} from '@bthwani/api-client';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Command={requestId:string;body:string};
export function InternalNotes({client,session,id,open,pending,onUnauthorized,onForbidden}:{
 client:ReturnType<typeof productClient>;session:Session;id:number;open:boolean;pending:Map<number,Command>;
 onUnauthorized:()=>void;onForbidden:()=>void;
}){
 const [command,setCommand]=useState<Command|undefined>(()=>pending.get(id));
 const [body,setBody]=useState(()=>pending.get(id)?.body??'');
 const [page,setPage]=useState<SupportNotePage>();
 const [before,setBefore]=useState<number>();
 const [back,setBack]=useState<(number|undefined)[]>([]);
 const [version,setVersion]=useState(0);
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [busy,setBusy]=useState(false);
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const writing=useRef(false),sequence=useRef(0);
 function auth(e:unknown){
  if(e instanceof ServiceError&&(e.status===401||e.status===403)){
   setPage(undefined);
   handleScopedError(e);
   if(e.status===403)setError('لا تتوفر صلاحية الملاحظات الداخلية لهذا الحساب.');
   return true;
  }
  return false;
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: version requests a fresh read.
 useEffect(()=>{
  const n=++sequence.current;setPage(undefined);setError('');
  void client.supportNotes(session,id,before).then(p=>{if(n===sequence.current)setPage(p)})
   .catch(e=>{if(n===sequence.current&&!auth(e))setError('تعذّر تحميل الملاحظات الداخلية.')});
  return ()=>{sequence.current++};
 },[client,session,id,before,version]);
 async function submit(){
  if(writing.current||!open)return;
  const text=body.trim();if(!validOrderMessageBody(text))return;
  const intent=command??{requestId:crypto.randomUUID(),body:text};
  pending.set(id,intent);setCommand(intent);writing.current=true;setBusy(true);setNotice('');
  try{
   await client.addSupportNote(session,id,intent.requestId,intent.body);
   pending.delete(id);setCommand(undefined);setBody('');setBefore(undefined);setBack([]);setVersion(v=>v+1);
   setNotice('سُجّلت الملاحظة الداخلية.');
  }catch(e){
   if(e instanceof ServiceError&&[400,401,403,404,409].includes(e.status)){
    pending.delete(id);setCommand(undefined);setNotice('تعذّر تسجيل الملاحظة. حدّث الحالة.');auth(e);
   }else setNotice('لم يتأكد التسجيل. أعد محاولة الملاحظة نفسها.');
  }finally{writing.current=false;setBusy(false)}
 }
 const tail=page?.items.at(-1);
 return <Card title="ملاحظات داخلية للمشغلين فقط"><Space orientation="vertical" style={{width:'100%'}}>
  <Typography.Text type="secondary">لا تظهر هذه الملاحظات للعميل.</Typography.Text>
  {error?<Alert type="error" title={error}/>:null}
  {notice?<Typography.Text role="status">{notice}</Typography.Text>:null}
  <Space wrap><Button disabled={busy} onClick={()=>setVersion(v=>v+1)}>تحديث الملاحظات</Button>
   {back.length?<Button disabled={busy} onClick={()=>{setBefore(back.at(-1));setBack(v=>v.slice(0,-1))}}>السابق</Button>:null}
   {page?.more&&tail?<Button disabled={busy} onClick={()=>{setBack(v=>[...v,before]);setBefore(tail.id)}}>ملاحظات أقدم</Button>:null}
  </Space>
  {page?.items.length===0?<Typography.Text>لا توجد ملاحظات داخلية.</Typography.Text>:null}
  {page?.items.map(n=><Card size="small" key={n.id}>{n.body}</Card>)}
  {open?<><Input.TextArea aria-label="ملاحظة داخلية" value={body} disabled={busy||!!command} onChange={e=>setBody(e.target.value)}/>
   <MessageValidation value={body}/>
   <Button disabled={busy||!validOrderMessageBody(body.trim())} onClick={()=>void submit()}>{command?'إعادة محاولة الملاحظة':'حفظ ملاحظة داخلية'}</Button></>:null}
 </Space></Card>;
}
