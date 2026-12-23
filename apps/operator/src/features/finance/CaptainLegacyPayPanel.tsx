import {useCallback,useEffect,useRef,useState} from 'react';
import {formatMoney,isNonNilUuid,ServiceError,type productClient,type Session} from '@bthwani/api-client';
import {Alert,Button,Card,Form,Input,Modal,Select,Space,Table,Typography} from 'antd';
import {CaptainOrderLookup} from './CaptainOrderLookup';

type Client=ReturnType<typeof productClient>;
type Policy=Awaited<ReturnType<Client['captainPayPolicies']>>[number];
type Legacy=Awaited<ReturnType<Client['captainLegacyPay']>>[number];
type Intent={requestId:string;orderId:number;assignmentRevision:number;policyVersion:number;reason:string};
type Saved={key:string;intent:Intent};
type Props={client:Client;session:Session;scope:string;personId:number;policies:Policy[];onUnauthorized:()=>void};
const validId=(n:unknown):n is number=>typeof n==='number'&&Number.isSafeInteger(n)&&n>0;
const validReason=(s:unknown):s is string=>typeof s==='string'&&s===s.trim()&&s.length>0&&Array.from(s).length<=500&&!/\p{Cc}/u.test(s);
function readSaved(prefix:string):Saved[]{
 const result:Saved[]=[];
 for(let i=0;i<localStorage.length;i++){
  const key=localStorage.key(i);
  if(!key?.startsWith(prefix))continue;
  const value:unknown=JSON.parse(localStorage.getItem(key)??'null');
  if(!value||typeof value!=='object')throw new Error('Invalid saved resolution');
  const v=value as Partial<Intent>;
  if(!isNonNilUuid(v.requestId)||key!==prefix+v.requestId||!validId(v.orderId)||
   !validId(v.assignmentRevision)||!validId(v.policyVersion)||!validReason(v.reason))
   throw new Error('Invalid saved resolution');
  result.push({key,intent:v as Intent});
 }
 return result.sort((a,b)=>a.key.localeCompare(b.key));
}

export function CaptainLegacyPayPanel({client,session,scope,personId,policies,onUnauthorized}:Props){
 const prefix='bthwani.captain-legacy-pay.v1.'+scope+'.request.';
 const [rows,setRows]=useState<Legacy[]>([]),[saved,setSaved]=useState<Saved[]>([]);
 const [selected,setSelected]=useState<Legacy>(),[version,setVersion]=useState<number>(),[reason,setReason]=useState('');
 const [ready,setReady]=useState(false),[busy,setBusy]=useState(false);
 const [lookupRevision,setLookupRevision]=useState(0);
 const [error,setError]=useState(''),[notice,setNotice]=useState('');
 const generation=useRef(0),running=useRef(false),live=useRef(true);
 const failure=useCallback((err:unknown)=>{
  if(err instanceof ServiceError&&err.status===401)onUnauthorized();
  else if(err instanceof ServiceError&&err.status===403){
   setRows([]);setSaved([]);setReady(false);setSelected(undefined);
   setError('ليس لهذا الحساب إذن تسوية أجور المهام السابقة.');
  }else setError('تعذّر التحقق من التسوية. حدّث السجلات أو أعد الطلب المحفوظ.');
 },[onUnauthorized]);
 const load=useCallback(async()=>{
  const id=++generation.current;setReady(false);
  try{
   const list=await client.captainLegacyPay(session);
   if(!live.current||id!==generation.current)return;
   setRows(list);setSaved(readSaved(prefix));setReady(true);setLookupRevision(n=>n+1);
  }catch(err){if(live.current&&id===generation.current)failure(err);}
 },[client,session,prefix,failure]);
 useEffect(()=>{
  live.current=true;void load();
  const storage=(event:StorageEvent)=>{
   if(event.key===null||event.key.startsWith(prefix)){
    try{setSaved(readSaved(prefix));}catch{setReady(false);setError('تعذّر قراءة طلبات التسوية المحفوظة.');}
   }
  };
  window.addEventListener('storage',storage);
  return ()=>{live.current=false;generation.current++;window.removeEventListener('storage',storage);};
 },[load,prefix]);
 async function submit(item:Saved){
  if(running.current)return;
  running.current=true;setBusy(true);setError('');setNotice('');
  try{
   localStorage.setItem(item.key,JSON.stringify(item.intent));
   setSaved(readSaved(prefix));
   let result:Awaited<ReturnType<Client['resolveCaptainLegacyPay']>>;
   try{
    const pending=client.resolveCaptainLegacyPay(session,item.intent);
    // The saved request remains visible if the response is lost.
    setSelected(undefined);
    result=await pending;
   }
   catch(err){
    // A conflict confirms this exact intent was not committed. Timeouts retain it.
    if(err instanceof ServiceError&&err.status===409){
     localStorage.removeItem(item.key);
     if(live.current){
      setSaved(readSaved(prefix));setSelected(undefined);
      await load();setError('تغيّرت حالة التسوية. راجع السجلات المحدّثة قبل إنشاء طلب جديد.');
     }
     return;
    }
    throw err;
   }
   const i=item.intent;
   if(result.requestId!==i.requestId||result.orderId!==i.orderId||result.assignmentRevision!==i.assignmentRevision||
    result.policyVersion!==i.policyVersion||result.reason!==i.reason)throw new Error('Unexpected resolution receipt');
   localStorage.removeItem(item.key);
   if(!live.current)return;
   setSaved(readSaved(prefix));setSelected(undefined);setNotice('تم تسجيل تسوية الأجر للطلب.');
   await load();
  }catch(err){if(live.current)failure(err);}
  finally{running.current=false;if(live.current)setBusy(false);}
 }
 function open(row:Legacy){
  setSelected(row);setVersion(undefined);setReason('');setError('');setNotice('');
 }
 const selectedPolicy=policies.find(p=>p.version===version&&p.currency===selected?.currency);
 function confirm(){
  if(!selected||selected.captainId===personId||!selectedPolicy||!validReason(reason.trim())||!ready||busy||saved.length)return;
  const intent:Intent={requestId:crypto.randomUUID(),orderId:selected.orderId,
   assignmentRevision:selected.assignmentRevision,policyVersion:selectedPolicy.version,reason:reason.trim()};
  void submit({key:prefix+intent.requestId,intent});
 }
 function retry(item:Saved){
  Modal.confirm({title:'إعادة طلب التسوية المحفوظ؟',
   content:'سيُعاد إرسال المرجع نفسه للطلب '+item.intent.orderId+' وفق السياسة '+item.intent.policyVersion+'.',
   okText:'تأكيد الاستعادة',cancelText:'إلغاء',onOk:()=>submit(item)});
 }
 return <Card title="تسوية أجور المهام السابقة">
  <Space orientation="vertical" size="middle" style={{width:'100%'}}>
   <Typography.Text type="secondary">تتطلب المهام السابقة مراجعة يدوية للسياسة والأجر قبل تسجيل التسوية.</Typography.Text>
   <Button disabled={busy} onClick={()=>{setError('');void load();}}>تحديث المهام السابقة</Button>
   {error?<Alert type="warning" showIcon title={error}/>:null}
   {notice?<Alert type="success" showIcon title={notice}/>:null}
   {saved.map(item=><Alert key={item.key} type="warning" showIcon title="طلب تسوية لم تُحسم نتيجته"
    description={'الطلب '+item.intent.orderId+' · السياسة '+item.intent.policyVersion+' · '+item.intent.reason}
    action={<Button disabled={busy||!ready} onClick={()=>retry(item)}>استعادة التسوية</Button>}/>)}
   <CaptainOrderLookup key={lookupRevision} title="البحث عن تسوية برقم الطلب" onUnauthorized={onUnauthorized}
    load={id=>client.operatorLegacyCaptainPay(session,id)} render={row=><Space wrap>
     <Typography.Text>الطلب {row.orderId} · الكابتن {row.captainId} · {row.currency}</Typography.Text>
     {row.captainId===personId?<Typography.Text type="secondary">تتطلب مراجعة مشغل آخر</Typography.Text>:
      <Button disabled={!ready||busy||!!saved.length} onClick={()=>open(row)}>مراجعة الأجر</Button>}
    </Space>}/>
   <Typography.Text type="secondary">أحدث 100 مهمة تحتاج إلى مراجعة</Typography.Text>
   <Table<Legacy> rowKey={row=>row.orderId+':'+row.assignmentRevision} dataSource={rows}
    loading={!ready&&!error} pagination={{pageSize:10}} columns={[
     {title:'الطلب',dataIndex:'orderId'},{title:'التكليف',dataIndex:'assignmentRevision'},
     {title:'الكابتن',dataIndex:'captainId'},{title:'العملة',dataIndex:'currency'},
     {title:'الحالة',dataIndex:'stage'},
     {title:'الإجراء',render:(_,row)=>row.captainId===personId?<Typography.Text type="secondary">تتطلب مراجعة مشغل آخر</Typography.Text>:<Button disabled={!ready||busy||!!saved.length} onClick={()=>open(row)}>مراجعة الأجر</Button>},
    ]}/>
  </Space>
  <Modal title="مراجعة تسوية أجر سابق" open={!!selected} onCancel={()=>{if(!busy)setSelected(undefined);}}
   onOk={confirm} okText="تأكيد التسوية" cancelText="إلغاء" confirmLoading={busy}
   okButtonProps={{disabled:!ready||!!saved.length||!selectedPolicy||!validReason(reason.trim())}}
   cancelButtonProps={{disabled:busy}} mask={{closable:!busy}}>
   {selected?<Form layout="vertical">
    <Typography.Paragraph>الطلب {selected.orderId} · التكليف {selected.assignmentRevision} · الكابتن {selected.captainId} · {selected.stage}</Typography.Paragraph>
    <Form.Item label="سياسة الأجر المعتمدة" required>
     <Select aria-label="سياسة الأجر المعتمدة" placeholder="اختر السياسة بعد مراجعتها" value={version}
      onChange={setVersion} options={policies.filter(p=>p.currency===selected.currency).map(p=>({
       value:p.version,label:'الإصدار '+p.version+' · '+formatMoney(p.amountMinor,p.currency)+' · '+p.approvedAt,
      }))}/>
    </Form.Item>
    <Form.Item label="سبب التسوية" required>
     <Input.TextArea aria-label="سبب التسوية" maxLength={500} value={reason} onChange={e=>setReason(e.target.value)}/>
    </Form.Item>
    {selectedPolicy?<Typography.Paragraph>الأجر المختار {formatMoney(selectedPolicy.amountMinor,selectedPolicy.currency)} بتمويل المنصة.</Typography.Paragraph>:null}
   </Form>:null}
  </Modal>
 </Card>;
}
