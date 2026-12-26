import {useCallback,useEffect,useRef,useState} from 'react';
import {formatMoney,isNonNilUuid,parseMoneyInput,ServiceError,type productClient,type Session} from '@bthwani/api-client';
import {Alert,Button,Card,Form,Input,Modal,Space,Table,Typography} from 'antd';
import {CaptainLegacyPayPanel} from './CaptainLegacyPayPanel';
import {CaptainOrderLookup} from './CaptainOrderLookup';

type Client=ReturnType<typeof productClient>;
type Props={client:Client;session:Session;onUnauthorized:()=>void;onForbidden:()=>void};
type Policy=Awaited<ReturnType<Client['captainPayPolicies']>>[number];
type Earning=Awaited<ReturnType<Client['operatorCaptainEarnings']>>[number];
type Intent={requestId:string;currency:string;amountMinor:number};
type Saved={key:string;intent:Intent};

function savedIntents(prefix:string):Saved[]{
 const found:Saved[]=[];
 for(let i=0;i<localStorage.length;i++){
  const key=localStorage.key(i);
  if(!key?.startsWith(prefix))continue;
  const value:unknown=JSON.parse(localStorage.getItem(key)??'null');
  if(!value||typeof value!=='object')throw new Error('Invalid saved approval');
  const v=value as Partial<Intent>;
  if(typeof v.requestId!=='string'||!isNonNilUuid(v.requestId)||key!==prefix+v.requestId||
   typeof v.currency!=='string'||!(/^[A-Z]{3}$/).test(v.currency)||
   typeof v.amountMinor!=='number'||!Number.isSafeInteger(v.amountMinor)||v.amountMinor<=0)
   throw new Error('Invalid saved approval');
  found.push({key,intent:v as Intent});
 }
 return found.sort((a,b)=>a.key.localeCompare(b.key));
}
function matches(policy:Policy,intent:Intent){
 return policy.requestId===intent.requestId&&policy.currency===intent.currency&&
  policy.amountMinor===intent.amountMinor&&policy.funding==='platform';
}
export function CaptainPayPanel(props:Props){
 const {client,session,onUnauthorized}=props;
 const [verified,setVerified]=useState<{client:Client;session:Session;scope:string;personId:number}>();
 const [failed,setFailed]=useState(false),[attempt,setAttempt]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: attempt retries identity verification.
 useEffect(()=>{
  let live=true;setFailed(false);
  void client.me(session).then(profile=>{
   const scope=client.context(session);
   if(!scope||!/^[a-f0-9]{64}$/.test(scope))throw new Error('Missing account scope');
   if(live)setVerified({client,session,scope,personId:profile.personId});
  }).catch((err:unknown)=>{
   if(!live)return;
   if(err instanceof ServiceError&&err.status===401)onUnauthorized();
   else setFailed(true);
  });
  return ()=>{live=false;};
 },[client,session,onUnauthorized,attempt]);
 if(!verified||verified.client!==client||verified.session!==session)
  return failed?<Alert type="warning" title="تعذّر التحقق من الحساب" action={<Button onClick={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button>}/>:<Alert type="info" title="جارٍ التحقق من الحساب…"/>;
 return <PayWorkspace key={verified.scope} {...props} scope={verified.scope} personId={verified.personId}/>;
}
function PayWorkspace({client,session,onUnauthorized,scope,personId}:Props&{scope:string;personId:number}){
 const prefix='bthwani.captain-pay.v1.'+scope+'.request.';
 const [policies,setPolicies]=useState<Policy[]>([]),[earnings,setEarnings]=useState<Earning[]>([]);
 const [saved,setSaved]=useState<Saved[]>([]),[ready,setReady]=useState(false),[busy,setBusy]=useState(false);
 const [error,setError]=useState(''),[notice,setNotice]=useState('');
 const [currency,setCurrency]=useState('YER'),[amount,setAmount]=useState('');
 const running=useRef(false),live=useRef(true);
 const handleError=useCallback((err:unknown)=>{
  if(err instanceof ServiceError&&err.status===401)onUnauthorized();
  else if(err instanceof ServiceError&&err.status===403){
   setPolicies([]);setEarnings([]);setSaved([]);setReady(false);
   setError('ليس لهذا الحساب إذن إدارة سياسة الأجر أو قراءة قيود الأرباح.');
  }
  else setError('تعذّر التحقق من النتيجة. أعد التحميل أو استعد الطلب المحفوظ.');
 },[onUnauthorized]);
 const load=useCallback(async()=>{
  setReady(false);
  try{
   const [pRes,eRes]=await Promise.allSettled([client.captainPayPolicies(session),client.operatorCaptainEarnings(session)]);
   if(!live.current)return;
   const authError=[pRes,eRes].find((r):r is PromiseRejectedResult=>r.status==='rejected'&&r.reason instanceof ServiceError&&(r.reason.status===401||r.reason.status===403));
   if(authError){handleError(authError.reason);return;}
   const failedLabels:string[]=[];
   if(pRes.status==='fulfilled'){
    const p=pRes.value;
    setPolicies(p);
    const remaining=savedIntents(prefix).filter(item=>{
     if(p.some(row=>matches(row,item.intent))){localStorage.removeItem(item.key);return false;}
     return true;
    });
    setSaved(remaining);setReady(true);
   }else{
    setPolicies([]);setSaved([]);failedLabels.push('سياسات الأجور');
   }
   if(eRes.status==='fulfilled'){setEarnings(eRes.value);}
   else{setEarnings([]);failedLabels.push('قيود الأرباح');}
   if(failedLabels.length>0){
    setError(`تعذّر تحميل: ${failedLabels.join('، ')}. أعد التحميل أو استعد الطلب المحفوظ.`);
   }else{
    setError('');
   }
  }catch(err){if(live.current)handleError(err);}
 },[client,session,prefix,handleError]);
 useEffect(()=>{
  live.current=true;void load();
  const storage=(event:StorageEvent)=>{
   if(event.key===null||event.key.startsWith(prefix)){
    try{setSaved(savedIntents(prefix));}catch{setReady(false);setError('تعذّر قراءة طلبات الاعتماد المحفوظة.');}
   }
  };
  window.addEventListener('storage',storage);
  return ()=>{live.current=false;window.removeEventListener('storage',storage);};
 },[load,prefix]);
 async function submit(item:Saved){
  if(running.current)return;
  running.current=true;setBusy(true);setError('');setNotice('');
  try{
   // Persist before sending. Replays always retain the original request identifier.
   localStorage.setItem(item.key,JSON.stringify(item.intent));
   setSaved(savedIntents(prefix));
   const result=await client.approveCaptainPayPolicy(session,item.intent);
   if(!matches(result,item.intent))throw new Error('Unexpected approval receipt');
   localStorage.removeItem(item.key);
   if(!live.current)return;
   setPolicies(old=>[result,...old.filter(p=>p.requestId!==result.requestId)]);
   setSaved(savedIntents(prefix));setAmount('');setNotice('تم اعتماد سياسة الأجر وتسجيلها.');
  }catch(err){if(live.current)handleError(err);}
  finally{running.current=false;if(live.current)setBusy(false);}
 }
 const minor=parseMoneyInput(amount,currency);
 function confirmNew(){
  if(!ready||busy||saved.length||minor===null||minor<=0)return;
  const intent={requestId:crypto.randomUUID(),currency,amountMinor:minor};
  Modal.confirm({title:'اعتماد سياسة أجر الكابتن؟',
   content:'المبلغ '+formatMoney(minor,currency)+' لكل مهمة مؤهلة. التمويل من المنصة. يُثبّت الإصدار عند قبول المهمة.',
   okText:'تأكيد الاعتماد',cancelText:'إلغاء',
   onOk:()=>submit({key:prefix+intent.requestId,intent})});
 }
 function confirmRetry(item:Saved){
  Modal.confirm({title:'إعادة طلب الاعتماد المحفوظ؟',
   content:'سيُعاد إرسال المرجع نفسه بمبلغ '+formatMoney(item.intent.amountMinor,item.intent.currency)+'.',
   okText:'تأكيد الاستعادة',cancelText:'إلغاء',onOk:()=>submit(item)});
 }
 return <Space orientation="vertical" size="large" style={{width:'100%'}}>
  {error?<Alert type="warning" showIcon title={error}/>:null}
  {notice?<Alert type="success" showIcon title={notice}/>:null}
  <Button disabled={busy} onClick={()=>{setError('');void load();}}>تحديث السجلات</Button>
  {saved.map(item=><Alert key={item.key} type="warning" showIcon title="طلب اعتماد لم تُحسم نتيجته"
   description={formatMoney(item.intent.amountMinor,item.intent.currency)+' · '+item.intent.requestId}
   action={<Button disabled={busy} onClick={()=>confirmRetry(item)}>استعادة الطلب</Button>}/>)}
  <Card title="سياسة أجر الكابتن التجريبية">
   <Typography.Paragraph>أجر ثابت تموّله المنصة للمهام المؤهلة. يُثبّت الإصدار عند قبول المهمة.</Typography.Paragraph>
   <Form layout="vertical" onFinish={confirmNew}>
    <Form.Item label="العملة" required><Input aria-label="العملة" value={currency} maxLength={3}
     onChange={e=>setCurrency(e.target.value.toUpperCase())}/></Form.Item>
    <Form.Item label="الأجر لكل مهمة" required><Input aria-label="الأجر لكل مهمة" value={amount}
     inputMode="decimal" onChange={e=>setAmount(e.target.value)}/></Form.Item>
    <Button type="primary" htmlType="submit" loading={busy} disabled={!ready||!!saved.length||minor===null||minor<=0}>مراجعة الاعتماد</Button>
   </Form>
  </Card>
  <Card title="سجل السياسات">
   <Table<Policy> rowKey="requestId" dataSource={policies} loading={!ready&&!error} pagination={{pageSize:10}}
    columns={[
     {title:'الإصدار',dataIndex:'version'},
     {title:'الأجر',render:(_,row)=>formatMoney(row.amountMinor,row.currency)},
     {title:'التمويل',render:()=> 'المنصة'},
     {title:'وقت الاعتماد',dataIndex:'approvedAt'},
    ]}/>
  </Card>
  {ready?<CaptainLegacyPayPanel client={client} session={session} scope={scope} policies={policies} personId={personId} onUnauthorized={onUnauthorized}/>:null}
  <Card title="قيود أرباح الكباتن">
   <CaptainOrderLookup title="البحث عن قيد برقم الطلب" onUnauthorized={onUnauthorized}
    load={id=>client.operatorCaptainEarning(session,id)} render={row=><Typography.Text>الطلب {row.orderId} · الكابتن {row.captainId} · {formatMoney(row.amountMinor,row.currency)} · السياسة {row.policyVersion} · القيد {row.entryId}</Typography.Text>}/>
   <Typography.Text type="secondary">أحدث 100 قيد</Typography.Text>
   <Table<Earning> rowKey="entryId" dataSource={earnings} pagination={{pageSize:10}}
    columns={[
     {title:'الكابتن',dataIndex:'captainId'},
     {title:'الطلب',dataIndex:'orderId'},
     {title:'الأجر',render:(_,row)=>formatMoney(row.amountMinor,row.currency)},
     {title:'إصدار السياسة',dataIndex:'policyVersion'},
     {title:'القيد',dataIndex:'entryId'},
    ]}/>
  </Card>
 </Space>;
}
