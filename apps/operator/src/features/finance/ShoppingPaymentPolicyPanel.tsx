import {useCallback,useEffect,useState} from 'react';
import {Alert,Button,Card,InputNumber,Space,Typography} from 'antd';
import {ServiceError,type Session,type productClient} from '@bthwani/api-client';
import {OperatorWriteScope} from '../session/OperatorWriteScope';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Props={client:ReturnType<typeof productClient>;session:Session;active:boolean;
 onUnauthorized:()=>void;onForbidden:()=>void};
type Policy={revision:number;initialBps:number;canPublish:boolean};
type Command={revision:number;initialBps:number;requestId:string};
export function ShoppingPaymentPolicyPanel(props:Props){
 return <OperatorWriteScope {...props}>{scope=><Workspace key={scope} {...props} scope={scope}/>}</OperatorWriteScope>;
}
function Workspace({client,session,active,scope,onUnauthorized,onForbidden}:Props & {scope:string}){
 const {handle,capture}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [policy,setPolicy]=useState<Policy>(),[rate,setRate]=useState<number|null>(null);
 const [pending,setPending]=useState<Command>(),[ready,setReady]=useState(false);
 const [busy,setBusy]=useState(false),[notice,setNotice]=useState('');
 const key='bthwani.shopping-payment-policy.v1.'+scope;
 const load=useCallback(async()=>{
  const current=capture();
  try{const p=await client.operatorShoppingPaymentPolicy(session);if(current()){setPolicy(p);setRate(p.initialBps/100)}}
  catch(e){if(current()){setPolicy(undefined);handle(e);setNotice('تعذر تحميل سياسة الدفع.')}}
 },[client,session,capture,handle]);
 useEffect(()=>{
  if(!active)return;
  try{
   const raw=localStorage.getItem(key);
   if(raw){const c=JSON.parse(raw) as Command;
    if(!Number.isSafeInteger(c.revision)||c.revision<1||!Number.isInteger(c.initialBps)||c.initialBps<1||c.initialBps>10000||
      typeof c.requestId!=='string'||!/^[a-f0-9-]{36}$/.test(c.requestId))throw new Error('Invalid checkpoint');
    setPending(c);
   }
   setReady(true);
  }catch{setNotice('تعذر قراءة محاولة النشر المحفوظة.');setReady(false)}
  void load();
 },[active,key,load]);
 async function publish(){
  if(!policy?.canPublish||!ready||busy||rate===null)return;
  const current=capture();
  try{
   const command=pending??{revision:policy.revision,initialBps:Math.round(rate*100),requestId:crypto.randomUUID()};
   localStorage.setItem(key,JSON.stringify(command));setPending(command);setBusy(true);setNotice('');
   await client.setShoppingPaymentPolicy(session,command);
   localStorage.removeItem(key);if(!current())return;
   setPending(undefined);setNotice('نُشرت السياسة للِعروض الجديدة.');await load();
  }catch(e){
   if(!current())return;
   handle(e);
   if(e instanceof ServiceError&&[400,403,409].includes(e.status)){
    localStorage.removeItem(key);setPending(undefined);await load();setNotice('تعذر النشر. راجع السياسة والصلاحية الحالية.');
   }else setNotice('نتيجة النشر غير مؤكدة. أعد محاولة العملية المحفوظة.');
  }finally{if(current())setBusy(false)}
 }
 return <Card title="سياسة دفعات التسوق العالمي">
  <Space orientation="vertical" style={{width:'100%'}}>
   <Typography.Text>تُثبت الدفعات عند إصدار العرض. تغطي الدفعة الأولى تكلفة المنتج والشحن الدولي والرسوم على الأقل.</Typography.Text>
   {policy?<><Typography.Text>{'الإصدار '+policy.revision+' · النسبة الحالية '+policy.initialBps/100+'%'}</Typography.Text>
    <InputNumber aria-label="نسبة الدفعة الأولى" min={0.01} max={100} precision={2} value={rate}
     disabled={!policy.canPublish||busy||!!pending} onChange={setRate} addonAfter="%"/>
    {policy.canPublish?<Button type="primary" loading={busy} disabled={!ready||rate===null||(!pending&&(!Number.isFinite(rate)||rate<0.01||rate>100))}
      onClick={()=>void publish()}>{pending?'إعادة محاولة النشر':'نشر السياسة'}</Button>:<Typography.Text>صلاحية العرض فقط</Typography.Text>}</>:null}
   {notice?<Alert type="info" title={notice}/>:null}
   <Button disabled={busy} onClick={()=>void load()}>تحديث السياسة</Button>
  </Space>
 </Card>;
}
