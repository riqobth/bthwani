import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Space,Typography} from 'antd';
import {ServiceError,type productClient,type Session,type StoreSupportProjection} from '@bthwani/api-client';

type Props={client:ReturnType<typeof productClient>;session:Session;caseId:number};
export function StoreSupportRead(props:Props){
 return <Reader key={`${props.client.context(props.session)}:${props.caseId}`} {...props}/>;
}
function Reader({client,session,caseId}:Props){
 const [data,setData]=useState<StoreSupportProjection>(),[message,setMessage]=useState(''),[busy,setBusy]=useState(false);
 const [requested,setRequested]=useState(false);
 const sequence=useRef(0);
 const expiry=useRef<ReturnType<typeof setTimeout>|undefined>(undefined);
 useEffect(()=>{
  function invalidate(){sequence.current++;clearTimeout(expiry.current);setData(undefined);setBusy(false);setMessage('')}
  window.addEventListener('blur',invalidate);
  return ()=>{window.removeEventListener('blur',invalidate);clearTimeout(expiry.current);sequence.current++};
 },[]);
 async function request(){
  if(busy)return;
  setBusy(true);setMessage('');
  try{await client.requestStoreSupportAccess(session,caseId);setRequested(true);setMessage('أُرسل طلب الوصول إلى مالك المتجر.')}
  catch{setMessage('تعذّر طلب الوصول. أعد المحاولة.')}
  finally{setBusy(false)}
 }
 async function read(){
  const n=++sequence.current;setData(undefined);setBusy(true);setMessage('');
  try{const p=await client.readStoreSupportAccess(session,caseId);if(n===sequence.current){setData(p);clearTimeout(expiry.current);expiry.current=setTimeout(()=>{setData(undefined);setMessage('أعد القراءة للتحقق من التفويض.')},Math.max(0,Math.min(60000,Date.parse(p.expiresAt)-Date.now())))}}
  catch(e){if(n===sequence.current)setMessage(e instanceof ServiceError&&(e.status===403||e.status===404)?
   'لا يوجد وصول ساري لهذه الحالة. اطلب تفويضًا من مالك المتجر.':'تعذّر تحميل بيانات المتجر. أعد المحاولة.')}
  finally{if(n===sequence.current)setBusy(false)}
 }
 return <Card size="small" title="بيانات المتجر المصرّح بها">
  <Space direction="vertical" style={{width:'100%'}}>
   <Typography.Text type="secondary">تُسجّل كل قراءة، ويُتحقق من التفويض عند فتح البيانات.</Typography.Text>
   {message?<Alert type="warning" showIcon title={message}/>:null}
   {data?<><Typography.Text strong>{`طلب #${data.orderId} · متجر #${data.storeId} · ${data.status}`}</Typography.Text>
    {data.items.map(item=><Typography.Text key={item.id}>{`${item.name} · ${item.quantity} ${item.unit}`}</Typography.Text>)}</>:null}
   <Button disabled={busy||requested} onClick={()=>void request()}>طلب الوصول من مالك المتجر</Button>
   <Button disabled={busy} loading={busy} onClick={()=>void read()}>{data?'إعادة التحقق والقراءة':'قراءة البيانات المصرّح بها'}</Button>
  </Space>
 </Card>;
}
