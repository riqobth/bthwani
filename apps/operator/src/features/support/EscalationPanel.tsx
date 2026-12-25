import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Input,Space,Typography} from 'antd';
import {MessageValidation} from './MessageValidation';
import {ServiceError,validOrderMessageBody,type productClient,type Session,type SupportEscalation} from '@bthwani/api-client';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Command={requestId:string;reason:string};
export function EscalationPanel({client,session,id,open,pending,onUnauthorized,onForbidden}:{
 client:ReturnType<typeof productClient>;session:Session;id:number;open:boolean;pending:Map<number,Command>;
 onUnauthorized:()=>void;onForbidden:()=>void;
}){
 const [entry,setEntry]=useState<SupportEscalation|null>();
 const [command,setCommand]=useState(()=>pending.get(id));
 const [reason,setReason]=useState(()=>pending.get(id)?.reason??'');
 const [error,setError]=useState('');
 const [notice,setNotice]=useState('');
 const [busy,setBusy]=useState(false);
 const [version,setVersion]=useState(0);
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const writing=useRef(false);
 function auth(e:unknown){
  if(e instanceof ServiceError&&(e.status===401||e.status===403)){
   setEntry(undefined);
   handleScopedError(e);
   if(e.status===403)setError('لا تتوفر صلاحية التصعيد الداخلي لهذا الحساب.');
   return true;
  }
  return false;
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: version requests a fresh read.
 useEffect(()=>{
  let live=true;setEntry(undefined);setError('');
  void client.supportEscalation(session,id).then(e=>{if(live)setEntry(e)}).catch(e=>{
   if(live&&!auth(e))setError('تعذّر تحميل التصعيد الداخلي.');
  });
  return ()=>{live=false};
 },[client,session,id,version]);
 async function submit(){
  if(writing.current||(!open&&!command))return;
  const text=reason.trim();if(!validOrderMessageBody(text))return;
  const intent=command??{requestId:crypto.randomUUID(),reason:text};
  pending.set(id,intent);setCommand(intent);writing.current=true;setBusy(true);setNotice('');
  try{
   const result=await client.escalateSupportCase(session,id,intent.requestId,intent.reason);
   pending.delete(id);setCommand(undefined);setReason('');setEntry(result);setNotice('سُجّل التصعيد الداخلي.');
  }catch(e){
   if(e instanceof ServiceError&&[400,401,403,404,409].includes(e.status)){
    pending.delete(id);setCommand(undefined);setNotice('تعذّر تسجيل التصعيد. حدّث الحالة.');setVersion(v=>v+1);auth(e);
   }else setNotice('لم يتأكد التسجيل. أعد محاولة التصعيد نفسه.');
  }finally{writing.current=false;setBusy(false)}
 }
 return <Card title="التصعيد الداخلي"><Space orientation="vertical" style={{width:'100%'}}>
  <Typography.Text type="secondary">يظهر للمشغلين فقط. يُسجّل مرة واحدة ولا يغيّر الطلب أو الدفع.</Typography.Text>
  {error?<Alert type="error" title={error}/>:null}
  <Button disabled={busy} onClick={()=>setVersion(v=>v+1)}>تحديث التصعيد</Button>
  {notice?<Typography.Text role="status">{notice}</Typography.Text>:null}
  {entry?<Typography.Text>سبب التصعيد · {entry.reason} · مشغل {entry.actorId}</Typography.Text>:null}
  {((entry===null&&open)||!!command)?<><label htmlFor={`escalation-reason-${id}`}>سبب التصعيد</label><Input.TextArea id={`escalation-reason-${id}`} aria-label="سبب التصعيد" value={reason} disabled={busy||!!command} onChange={e=>setReason(e.target.value)}/>
   <MessageValidation value={reason}/>
    <Button disabled={busy||!validOrderMessageBody(reason.trim())} onClick={()=>void submit()}>{command?'إعادة محاولة التصعيد':'تصعيد الحالة'}</Button></>:null}
 </Space></Card>;
}
