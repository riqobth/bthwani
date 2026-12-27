import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Checkbox,Descriptions,Form,Input,Radio,Space,Tag,Typography} from 'antd';
import {formatMoney,isNonNilUuid,ServiceError,type productClient,type Session,type SyntheticMerchantPayoutReceipt,type SyntheticPayoutReview} from '@bthwani/api-client';
import {browserPayoutTabId,PayoutTabUnavailableError,withAbandonedPayoutTab} from '@bthwani/ui/shared/payout-tab';

type Client=ReturnType<typeof productClient>;
type Receipt=Omit<SyntheticMerchantPayoutReceipt,'merchantId'> & {merchantId?:number;captainId?:number};
type Role='merchant'|'captain';
const workflows={
 merchant:{
  list:(c:Client,s:Session)=>c.operatorPayouts(s),
  get:(c:Client,s:Session,id:string)=>c.operatorPayout(s,id),
  review:(c:Client,s:Session,id:string,r:SyntheticPayoutReview)=>c.reviewPayout(s,id,r),
  reconcile:(c:Client,s:Session,id:string)=>c.reconcilePayout(s,id),
 },
 captain:{
  list:(c:Client,s:Session)=>c.captainPayoutQueue(s),
  get:(c:Client,s:Session,id:string)=>c.operatorCaptainPayout(s,id),
  review:(c:Client,s:Session,id:string,r:SyntheticPayoutReview)=>c.reviewCaptainPayout(s,id,r),
  reconcile:(c:Client,s:Session,id:string)=>c.reconcileCaptainPayout(s,id),
 },
};
type Intent={requestId:string;action:'review';review:SyntheticPayoutReview}|{requestId:string;action:'reconcile'};
type Checkpoint={key:string;intent:Intent};
type Props={client:Client;session:Session;onUnauthorized:()=>void;onForbidden:()=>void;payoutRole:Role};
const labels:Record<SyntheticMerchantPayoutReceipt['status'],string>={
 pending:'بانتظار المراجعة',approved:'معتمد وبانتظار تأكيد المزود',confirmed:'تم التحويل',failed:'فشل التحويل',rejected:'مرفوض',
};
function readIntent(key:string):Intent|undefined{
 const raw=localStorage.getItem(key);
 if(!raw)return undefined;
 const v:unknown=JSON.parse(raw);
 if(!v||typeof v!=='object'||!('requestId'in v)||!isNonNilUuid(v.requestId)||
  v.requestId!==v.requestId.toLowerCase()||!('action'in v))throw new Error('Invalid payout checkpoint');
 if(v.action==='reconcile')return {requestId:v.requestId,action:'reconcile'};
 if(v.action!=='review'||!('review'in v)||!v.review||typeof v.review!=='object')throw new Error('Invalid payout checkpoint');
 const r=v.review as Partial<SyntheticPayoutReview>;
 if((r.decision!=='approve'&&r.decision!=='reject')||typeof r.reason!=='string'||!r.reason||
  r.reason!==r.reason.trim()||Array.from(r.reason).length>500||/\p{Cc}/u.test(r.reason))throw new Error('Invalid payout checkpoint');
 return {requestId:v.requestId,action:'review',review:{decision:r.decision,reason:r.reason}};
}
function readFirstCheckpoint(base:string,tabId:string):Checkpoint|undefined{
 // Transfer checkpoints from the previous browser format before deleting them.
 const legacy=readIntent(base);
 const oldPrefix=`${base}.request.`,oldKeys:string[]=[];
 for(let i=0;i<localStorage.length;i++){
  const key=localStorage.key(i);
  if(key?.startsWith(oldPrefix))oldKeys.push(key);
 }
 if(legacy)oldKeys.unshift(base);
 for(const key of oldKeys){
  const intent=readIntent(key);
  if(!intent)continue;
  const owned=newCheckpointKey(base,intent,tabId);
  localStorage.setItem(owned,JSON.stringify(intent));localStorage.removeItem(key);
 }
 const prefix=`${base}.tab.${tabId}.request.`,keys:string[]=[];
 for(let i=0;i<localStorage.length;i++){
  const key=localStorage.key(i);
  if(key?.startsWith(prefix))keys.push(key);
 }
 for(const key of keys.sort((a,b)=>a<b?-1:a>b?1:0)){
  const intent=readIntent(key);
  if(!intent)continue;
  const parts=key.slice(prefix.length).split('.');
  if(parts.length!==3||parts[0]!==intent.requestId||parts[1]!==intent.action||!isNonNilUuid(parts[2]))
   throw new Error('Invalid payout checkpoint key');
  return {key,intent};
 }
 return undefined;
}
function newCheckpointKey(base:string,intent:Intent,tabId:string){
 return `${base}.tab.${tabId}.request.${intent.requestId}.${intent.action}.${crypto.randomUUID()}`;
}
async function recoverAbandoned(base:string,tabId:string):Promise<boolean>{
 if(!navigator.locks)return false;
 const prefix=`${base}.tab.`,keys:string[]=[];
 for(let i=0;i<localStorage.length;i++){
  const key=localStorage.key(i);
  if(key?.startsWith(prefix))keys.push(key);
 }
 for(const key of keys.sort((a,b)=>a<b?-1:a>b?1:0)){
  const owner=key.slice(prefix.length).split('.')[0];
  if(owner===tabId||!isNonNilUuid(owner))continue;
  const recovered=await withAbandonedPayoutTab(owner,()=>{
   const intent=readIntent(key);
   if(!intent)return false;
   localStorage.setItem(newCheckpointKey(base,intent,tabId),JSON.stringify(intent));
   localStorage.removeItem(key);return true;
  });
  if(recovered)return true;
 }
 return false;
}
function resolved(intent:Intent,row:Receipt){
 return intent.action==='review'?row.status!=='pending':row.status!=='approved';
}
export function PayoutReviewWorkspace(props:Props){
 const {client,session,onUnauthorized}=props;
 const [verified,setVerified]=useState<{client:Client;session:Session;scope:string;personId:number}>();
 const [error,setError]=useState(''),[attempt,setAttempt]=useState(0);
 // biome-ignore lint/correctness/useExhaustiveDependencies: attempt retries identity verification.
 useEffect(()=>{
  let live=true;setError('');
  void client.me(session).then(profile=>{
   const scope=client.context(session);
   if(!scope||!/^[a-f0-9]{64}$/.test(scope))throw new Error('Account scope unavailable');
   if(live)setVerified({client,session,scope,personId:profile.personId});
  }).catch((cause:unknown)=>{
   if(!live)return;
   setVerified(undefined);
   if(cause instanceof ServiceError&&cause.status===401)onUnauthorized();
   else setError('تعذّر التحقق من حساب المشغل.');
  });
  return ()=>{live=false;};
 },[client,session,onUnauthorized,attempt]);
 if(!verified||verified.client!==client||verified.session!==session)
  return error?<Alert type="warning" title={error} action={<Button onClick={()=>setAttempt(n=>n+1)}>إعادة التحقق</Button>}/>:<Alert type="info" title="جارٍ التحقق من الحساب…"/>;
 return <Queue key={verified.scope} {...props} scope={verified.scope} personId={verified.personId}/>;
}
function Queue({client,session,onUnauthorized,scope,personId,payoutRole:role}:Props&{scope:string;personId:number}){
 const key=role==='merchant'?`bthwani.operator-payout.v1.${scope}`:`bthwani.operator-captain-payout.v1.${scope}`;
 const workflow=workflows[role];
 const [rows,setRows]=useState<Receipt[]>([]);
 const [checkpoint,setCheckpoint]=useState<Checkpoint>();
 const intent=checkpoint?.intent;
 const [selected,setSelected]=useState<string>();
 const [choice,setChoice]=useState<'approve'|'reject'>('approve');
 const [reason,setReason]=useState('');
 const [confirmed,setConfirmed]=useState(false);
 const [ready,setReady]=useState(false),[busy,setBusy]=useState(false);
 const [error,setError]=useState(''),[notice,setNotice]=useState('');
 const [attempt,setAttempt]=useState(0);
 const generation=useRef(0),running=useRef(false),refreshDeferred=useRef(false);
 const tab=useRef('');
 function replace(row:Receipt){
  setRows(old=>[row,...old.filter(r=>r.requestId!==row.requestId)]);
 }
 function clear(savedKey:string){localStorage.removeItem(savedKey);setCheckpoint(undefined);}
 function failure(cause:unknown){
  if(cause instanceof PayoutTabUnavailableError){setRows([]);setReady(false);setError('تتطلب مراجعة السحب متصفحًا يدعم عزل علامات التبويب عبر اتصال آمن HTTPS. افتح الصفحة في متصفح مدعوم ثم أعد التحميل.');}
  else if(cause instanceof ServiceError&&cause.status===401){setRows([]);setReady(false);onUnauthorized();}
  else if(cause instanceof ServiceError&&cause.status===403){setRows([]);setReady(false);setError('ليس لهذا الحساب إذن مراجعة طلبات السحب.');}
  else setError('تعذّر التحقق من السحب. احتفظنا بالمرجع لاستعادة النتيجة.');
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: attempt refreshes the queue and saved command.
 useEffect(()=>{
  const id=++generation.current;setBusy(true);setReady(false);setError('');
  async function load(){
   try{
    const tabId=await browserPayoutTabId();
    if(generation.current!==id)return;
    tab.current=tabId;
    const list=await workflow.list(client,session);
    let saved=readFirstCheckpoint(key,tabId);
    const recovered:Receipt[]=[];
    while(saved&&generation.current===id){
     const result=await workflow.get(client,session,saved.intent.requestId);
     if(generation.current!==id)return;
     recovered.push(result);
     if(!resolved(saved.intent,result))break;
     localStorage.removeItem(saved.key);
     setNotice('تم التحقق من نتيجة الإجراء المحفوظ.');
     saved=readFirstCheckpoint(key,tabId);
    }
    if(generation.current!==id)return;
    setRows([...recovered,...list.filter(row=>!recovered.some(r=>r.requestId===row.requestId))]);
    setCheckpoint(saved);
    if(saved)setNotice('تحقق من الإجراء المحفوظ قبل متابعة العمل.');
    setReady(true);
   }catch(cause){if(generation.current===id)failure(cause);}
   finally{if(generation.current===id)setBusy(false);}
  }
  void load();
  return ()=>{generation.current++;};
 },[client,session,key,attempt,workflow]);
 useEffect(()=>{
  const onStorage=(event:StorageEvent)=>{
   if(event.storageArea!==localStorage||
    (event.key!==null&&event.key!==key&&!event.key.startsWith(`${key}.request.`)&&
     !event.key.startsWith(`${key}.tab.${tab.current}.request.`)))return;
   if(running.current)refreshDeferred.current=true;
   else setAttempt(n=>n+1);
  };
  window.addEventListener('storage',onStorage);
  return ()=>window.removeEventListener('storage',onStorage);
 },[key]);
 async function recoverPrevious(){
  if(running.current||!ready||intent)return;
  running.current=true;setBusy(true);setError('');setNotice('');
  try{
   const recovered=await recoverAbandoned(key,tab.current);
   if(recovered)setAttempt(n=>n+1);
   else setNotice('لا يوجد إجراء محفوظ من علامة تبويب مغلقة للاستعادة.');
  }catch{setError('تعذّرت استعادة الإجراء المحفوظ.');}
  finally{running.current=false;setBusy(false);}
 }
 async function execute(command:Intent){
  if(running.current||!ready)return;
  if(command.action==='review'&&(!command.review.reason||command.review.reason!==command.review.reason.trim()||
   Array.from(command.review.reason).length>500||/\p{Cc}/u.test(command.review.reason)||
   (command.review.decision==='approve'&&!confirmed))){
   setError('أدخل سبب القرار وأكد مراجعة الوجهة والمبلغ.');return;
  }
  const id=generation.current;
  running.current=true;setBusy(true);setError('');setNotice('');
  let sent=false,hadSaved=false,actionKey:string|undefined;
  try{
   await client.me(session);
   if(client.context(session)!==scope)throw new ServiceError(401);
   if(generation.current!==id)return;
   const saved=readFirstCheckpoint(key,tab.current);
   hadSaved=!!saved;
   if(saved&&JSON.stringify(saved.intent)!==JSON.stringify(command)){
    setAttempt(n=>n+1);return;
   }
   actionKey=saved?.key??newCheckpointKey(key,command,tab.current);
   localStorage.setItem(actionKey,JSON.stringify(command));setCheckpoint({key:actionKey,intent:command});
   sent=true;
   const result=command.action==='review'
    ?await workflow.review(client,session,command.requestId,command.review)
    :await workflow.reconcile(client,session,command.requestId);
   if(generation.current!==id)return;
   replace(result);clear(actionKey);setSelected(undefined);setReason('');setConfirmed(false);
   setAttempt(n=>n+1);
   setNotice(command.action==='review'?'سُجّل قرار المالية.':'تمت مطابقة حالة المزود.');
  }catch(cause){
   if(generation.current!==id)return;
   if(cause instanceof ServiceError&&[401,403].includes(cause.status)){failure(cause);return;}
   if(!sent){setError('تعذّر حفظ الإجراء. لم يُرسل الطلب.');return;}
   try{
    const result=await workflow.get(client,session,command.requestId);
    if(generation.current!==id)return;
    replace(result);
    if((command.action==='review'&&result.status!=='pending')||
     (command.action==='reconcile'&&result.status!=='approved')){
     if(actionKey)clear(actionKey);setSelected(undefined);setConfirmed(false);setReason('');
     setAttempt(n=>n+1);
     setNotice('تم التحقق من النتيجة المسجلة. راجع الحالة المعروضة.');
    }else{
     setError('لم تتضح نتيجة الإجراء. تحقق من المرجع نفسه قبل إعادة المحاولة.');
     if(!hadSaved&&command.action==='review'&&cause instanceof ServiceError&&[400,409].includes(cause.status)){
      if(actionKey)clear(actionKey);setSelected(undefined);setConfirmed(false);
      setAttempt(n=>n+1);
      setError('رُفض الإجراء ولم يُسجّل القرار. راجع الطلب من جديد.');
     }
    }
   }catch(readError){failure(readError);}
  }finally{
   running.current=false;
   if(generation.current===id){
    setBusy(false);
    if(refreshDeferred.current){refreshDeferred.current=false;setAttempt(n=>n+1);}
   }
  }
 }
 function select(row:Receipt){
  setSelected(row.requestId);setChoice('approve');setReason('');setConfirmed(false);setError('');setNotice('');
 }
 return <Card title={role==='merchant'?'مراجعة سحب مستحقات التجار التجريبية':'مراجعة سحب أرباح الكباتن التجريبية'}>
  <Space orientation="vertical" size="middle" style={{width:'100%'}}>
   <Typography.Text type="secondary">راجع المبلغ والمحفظة المعتمدة قبل تسجيل القرار. يبقى المبلغ محجوزًا إلى أن يؤكد المزود النتيجة.</Typography.Text>
   <Button disabled={busy} onClick={()=>{setSelected(undefined);setConfirmed(false);setAttempt(n=>n+1);}}>تحديث طلبات السحب</Button>
   {navigator.locks&&ready&&!intent&&<Button disabled={busy} onClick={()=>void recoverPrevious()}>استعادة إجراء من علامة تبويب مغلقة</Button>}
   {error&&<Alert type="warning" showIcon title={error}/>}
   {notice&&<Alert type="info" showIcon title={notice}/>}
   {intent&&ready&&<Space orientation="vertical">
    <Typography.Text>إجراء محفوظ للتحقق · {intent.requestId}</Typography.Text>
    {intent.action==='review'&&<>
     <Typography.Text>{intent.review.decision==='approve'?'اعتماد':'رفض'} · {intent.review.reason}</Typography.Text>
     {intent.review.decision==='approve'&&<Checkbox checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}>أؤكد مراجعة المبلغ والوجهة</Checkbox>}
    </>}
    <Button disabled={busy||(intent.action==='review'&&intent.review.decision==='approve'&&!confirmed)}
     onClick={()=>void execute(intent)}>إعادة الإجراء نفسه</Button>
    <Button disabled={busy} onClick={()=>setAttempt(n=>n+1)}>التحقق من النتيجة</Button>
   </Space>}
   {busy&&<Typography.Text role="status">جارٍ التحقق…</Typography.Text>}
   {ready&&!rows.length&&<Typography.Text type="secondary">لا توجد طلبات سحب.</Typography.Text>}
   {ready&&rows.map(row=><section key={row.requestId} aria-label={`طلب سحب ${row.requestId}`}>
    <Typography.Title level={5}>{role==='merchant'?'التاجر':'الكابتن'} {role==='merchant'?row.merchantId:row.captainId} · {formatMoney(row.amountMinor,row.currency)}</Typography.Title>
    <Tag color={row.status==='confirmed'?'success':row.status==='failed'||row.status==='rejected'?'error':'warning'}>{labels[row.status]}</Tag>
    <Descriptions size="small" column={1} items={[
     {key:'request',label:'مرجع الطلب',children:<span dir="ltr">{row.requestId}</span>},
     {key:'provider',label:'المزود',children:row.provider},
     {key:'wallet',label:'المحفظة المعتمدة عند الطلب',children:<span dir="ltr">{row.walletReference} · {row.bindingVersion}</span>},
     {key:'hold',label:'قيد الحجز',children:row.holdEntryId},
     ...(row.settlementEntryId===null?[]:[{key:'settlement',label:'قيد التسوية',children:row.settlementEntryId}]),
     ...(row.reason?[{key:'reason',label:'سبب القرار',children:row.reason}]:[]),
    ]}/>
    {!intent&&row.personId!==personId&&row.status==='pending'&&selected!==row.requestId&&
     <Button disabled={busy} onClick={()=>select(row)}>مراجعة السحب</Button>}
    {!intent&&row.personId!==personId&&row.status==='approved'&&
     <Button disabled={busy} onClick={()=>void execute({requestId:row.requestId,action:'reconcile'})}>إرسال ومطابقة التحويل</Button>}
    {selected===row.requestId&&row.status==='pending'&&!intent&&<Form layout="vertical" onFinish={()=>{
     if(!reason.trim()||(choice==='approve'&&!confirmed))return;
     void execute({requestId:row.requestId,action:'review',review:{decision:choice,reason:reason.trim()}});
    }}>
     <Form.Item label="القرار">
      <Radio.Group value={choice} onChange={e=>{setChoice(e.target.value);setConfirmed(false);}}>
       <Radio value="approve">اعتماد</Radio><Radio value="reject">رفض</Radio>
      </Radio.Group>
     </Form.Item>
     <Form.Item label="سبب القرار" htmlFor={`payout-reason-${row.requestId}`} required>
      <Input.TextArea id={`payout-reason-${row.requestId}`} value={reason} maxLength={500} onChange={e=>setReason(e.target.value)}/>
     </Form.Item>
     {choice==='approve'&&<Form.Item><Checkbox checked={confirmed} onChange={e=>setConfirmed(e.target.checked)}>أؤكد مراجعة المبلغ والوجهة</Checkbox></Form.Item>}
     <Space wrap>
      <Button type="primary" htmlType="submit" disabled={busy||!reason.trim()||(choice==='approve'&&!confirmed)}>تأكيد القرار</Button>
      <Button disabled={busy} onClick={()=>setSelected(undefined)}>إلغاء</Button>
     </Space>
    </Form>}
   </section>)}
  </Space>
 </Card>;
}
