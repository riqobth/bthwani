import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Form,Input,Modal,Space,Tag,Typography} from 'antd';
import {parseIntegerInput,ServiceError,type productClient,type Session} from '@bthwani/api-client';
import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {OperatorWriteScope} from '../session/OperatorWriteScope';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Client=ReturnType<typeof productClient>;
type Props={client:Client;session:Session;active:boolean;onUnauthorized:()=>void;onForbidden:()=>void};
type Policy={version:number;reminderSeconds:number;acceptEscalationSeconds:number;pickupEscalationSeconds:number;publishedAt:string};
type Command={requestId:string;expectedVersion:number;reminderSeconds:number;acceptEscalationSeconds:number;pickupEscalationSeconds:number};
const fields=[
 {key:'reminderSeconds',label:'تذكير المتجر بالرد',description:'من أول تحقق لأهلية الدفع والمخزون'},
 {key:'acceptEscalationSeconds',label:'تصعيد عدم رد المتجر',description:'من أول تحقق لأهلية الدفع والمخزون'},
 {key:'pickupEscalationSeconds',label:'إحالة الطلب غير المستلم للدعم',description:'من جاهزية طلب الاستلام'},
] as const;
type Field=typeof fields[number]['key'];
const min=60,max=2592000;
function valid(value:unknown):value is Command{
 if(!value||typeof value!=='object'||Array.isArray(value))return false;
 const c=value as Record<string,unknown>;
 return Object.keys(c).length===5&&typeof c.requestId==='string'&&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(c.requestId)&&
  c.requestId!=='00000000-0000-0000-0000-000000000000'&&Number.isSafeInteger(c.expectedVersion)&&
  Number(c.expectedVersion)>=0&&Number(c.expectedVersion)<Number.MAX_SAFE_INTEGER&&
  fields.every(({key})=>Number.isSafeInteger(c[key])&&Number(c[key])>=min&&Number(c[key])<=max)&&
  Number(c.reminderSeconds)<Number(c.acceptEscalationSeconds);
}
function prefix(scope:string){return `bthwani.order-attention.v1.${scope}.`}
function saved(scope:string):Command[]{
 const start=prefix(scope),result:Command[]=[];
 for(let i=0;i<localStorage.length;i++){
  const key=localStorage.key(i);
  if(!key?.startsWith(start))continue;
  const value:unknown=JSON.parse(localStorage.getItem(key)??'null');
  if(!valid(value)||key!==start+value.requestId)throw new Error('Invalid checkpoint');
  result.push(value);
 }
 return result;
}
function store(scope:string,c:Command){
 if(!valid(c))throw new Error('Invalid command');
 const pending=saved(scope);
 if(pending.some(p=>JSON.stringify(p)!==JSON.stringify(c)))throw new Error('Unresolved publication');
 const key=prefix(scope)+c.requestId,raw=JSON.stringify(c);
 localStorage.setItem(key,raw);
 if(localStorage.getItem(key)!==raw)throw new Error('Checkpoint unavailable');
}
function remove(scope:string,c:Command){
 const key=prefix(scope)+c.requestId,raw=localStorage.getItem(key);
 if(raw!==null&&raw!==JSON.stringify(c))throw new Error('Checkpoint changed');
 localStorage.removeItem(key);
}
export function OrderAttentionPolicySummary({policy}:{policy:Policy}){
 return <Space orientation="vertical" size="small">
  {fields.map(({key,label,description})=><Typography.Text key={key}>{label} · {policy[key]} ثانية · {description}</Typography.Text>)}
  <Typography.Text type="secondary">الإصدار {policy.version} · نُشر في {formatProductDateTime(policy.publishedAt)}</Typography.Text>
 </Space>;
}
export function OrderAttentionPolicyPanel(props:Props){
 return <OperatorWriteScope {...props}>{scope=><Workspace key={scope} {...props} scope={scope}/>}</OperatorWriteScope>;
}
function Workspace({client,session,scope,onUnauthorized,onForbidden}:Props&{scope:string}){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [policy,setPolicy]=useState<Policy|null>(null);
 const [ready,setReady]=useState(false);
 const [pending,setPending]=useState<Command[]>([]);
 const [draft,setDraft]=useState<Record<Field,string>|null>(null);
 const [base,setBase]=useState(0);
 const [review,setReview]=useState<Command|null>(null);
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState('');
 const [error,setError]=useState('');
 const live=useRef(true),generation=useRef(0),writing=useRef(false);
 const load=useCallback(async()=>{
  const n=++generation.current;
  setReady(false);setError('');
  try{
   const checkpoints=saved(scope),value=await client.operatorOrderAttentionPolicy(session);
   if(!live.current||n!==generation.current)return;
   setPending(checkpoints);setPolicy(value);setReady(true);
  }catch(e){
   if(!live.current||n!==generation.current)return;
   setPolicy(null);setPending([]);setDraft(null);setReview(null);
   if(handle(e)){if(e instanceof ServiceError&&e.status===403)setError('لا تتوفر صلاحية إدارة سياسة الطلب.');return}
   setError('تعذّر تحميل السياسة أو طلبات الاعتماد المحفوظة.');
  }
 },[client,session,scope,handle]);
 useEffect(()=>{
  live.current=true;void load();
  const refresh=()=>{if(!writing.current)void load()};
  const visible=()=>{if(document.visibilityState==='visible')refresh()};
  const storage=(e:StorageEvent)=>{if(e.key===null||e.key.startsWith(prefix(scope)))refresh()};
  window.addEventListener('focus',refresh);document.addEventListener('visibilitychange',visible);window.addEventListener('storage',storage);
  return ()=>{live.current=false;generation.current++;window.removeEventListener('focus',refresh);
   document.removeEventListener('visibilitychange',visible);window.removeEventListener('storage',storage)};
 },[load,scope]);
 function edit(){
  setBase(policy?.version??0);
  setDraft({reminderSeconds:policy?String(policy.reminderSeconds):'',
   acceptEscalationSeconds:policy?String(policy.acceptEscalationSeconds):'',
   pickupEscalationSeconds:policy?String(policy.pickupEscalationSeconds):''});
  setMessage('');setError('');
 }
 function prepare(){
  if(!draft||!ready||pending.length||base!==(policy?.version??0))return;
  try{
   const c={requestId:crypto.randomUUID(),expectedVersion:base,
    reminderSeconds:parseIntegerInput(draft.reminderSeconds,min,max),
    acceptEscalationSeconds:parseIntegerInput(draft.acceptEscalationSeconds,min,max),
    pickupEscalationSeconds:parseIntegerInput(draft.pickupEscalationSeconds,min,max)};
   if(!valid(c)){setError('أدخل مددًا بين 60 و2592000 ثانية، واجعل التذكير قبل التصعيد.');return}
   setError('');setReview(c);
  }catch{setError('تعذّر إنشاء معرّف آمن للطلب.')}
 }
 async function publish(c:Command){
  if(writing.current)return;
  writing.current=true;generation.current++;setBusy(true);setError('');setMessage('');
  let sent=false;
  try{
   store(scope,c);setPending(saved(scope));
   sent=true;
   const result=await client.publishOperatorOrderAttentionPolicy(session,c);
   if(result.version<=c.expectedVersion||fields.some(({key})=>result[key]!==c[key]))throw new Error('Unexpected receipt');
   remove(scope,c);
   if(!live.current)return;
   setDraft(null);setReview(null);setMessage(`اعتُمد الإصدار ${result.version}.`);await load();
  }catch(e){
   if(!live.current)return;
   setReview(null);
   if(sent&&e instanceof ServiceError&&[400,409].includes(e.status)){
    try{remove(scope,c)}catch{setError('تعذّر تنظيف طلب الاعتماد المحفوظ.');return}
    setDraft(null);setMessage('لم يُقبل الطلب. راجع الإصدار الحالي.');await load();
   }else if(handle(e)){
    setError('تعذّر التحقق من الصلاحية. احتُفظ بطلب الاعتماد للتحقق لاحقًا.');
   }else{
    setError(sent?'لم تتأكد نتيجة الاعتماد. أعد إرسال الطلب المحفوظ نفسه.':'تعذّر حفظ طلب الاعتماد. لم يُرسل الطلب.');
    try{setPending(saved(scope))}catch{setReady(false)}
   }
  }finally{writing.current=false;if(live.current)setBusy(false)}
 }
 return <Card title="مدد متابعة طلبات المتاجر" extra={<Tag>الطلبات</Tag>}>
  <Space orientation="vertical" size="middle" style={{width:'100%'}}>
   <Typography.Paragraph>تسري المدد على الطلبات الجديدة. يبدأ توقيت الرد عند رصد أهلية الدفع والمخزون، ويُصفّر عند رصد فقد الأهلية. إحالة طلب الاستلام للدعم لا تلغي الطلب ولا تفرض رسومًا أو استردادًا.</Typography.Paragraph>
   {error?<Alert type="warning" showIcon title={error}/>:null}
   {message?<Alert type="success" showIcon title={message}/>:null}
   {!ready&&!error?<Typography.Text role="status">جارٍ تحميل السياسة…</Typography.Text>:null}
   {ready?(policy?<OrderAttentionPolicySummary policy={policy}/>:<Alert type="info" title="لم تُضبط مدد المتابعة بعد."/>):null}
   {pending.map(c=><Alert key={c.requestId} type="warning" showIcon title="طلب اعتماد لم تُحسم نتيجته"
    description={fields.map(({key,label})=><div key={key}>{label} · {c[key]} ثانية</div>)}
    action={<Button disabled={busy} onClick={()=>setReview(c)}>مراجعة الطلب المحفوظ</Button>}/>)}
   {!draft?<Button type="primary" disabled={!ready||busy||pending.length>0} onClick={edit}>إنشاء إصدار سياسة</Button>:
    <Form layout="vertical" onFinish={prepare}>
     {base!==(policy?.version??0)?<Alert type="warning" title="تغيّر الإصدار الحالي. ألغِ المسودة وراجع السياسة."/>:null}
     {fields.map(({key,label,description})=><Form.Item key={key} label={`${label} · ${description} (ثانية)`} htmlFor={key} required>
      <Input id={key} inputMode="numeric" value={draft[key]} disabled={busy}
       onChange={e=>setDraft({...draft,[key]:e.target.value})}/>
     </Form.Item>)}
     <Space><Button type="primary" htmlType="submit" disabled={!ready||busy||pending.length>0}>مراجعة الاعتماد</Button>
      <Button disabled={busy} onClick={()=>setDraft(null)}>إلغاء المسودة</Button></Space>
    </Form>}
   <Button disabled={busy} onClick={()=>void load()}>تحديث السياسة</Button>
  </Space>
  <Modal open={!!review} title="مراجعة اعتماد سياسة الطلب" onCancel={()=>{if(!busy)setReview(null)}}
   footer={<Space><Button disabled={busy} onClick={()=>setReview(null)}>رجوع</Button>
    <Button type="primary" loading={busy} onClick={()=>{if(review)void publish(review)}}>تأكيد الاعتماد</Button></Space>}>
   {review?fields.map(({key,label,description})=><Typography.Paragraph key={key}>{label} · {review[key]} ثانية · {description}</Typography.Paragraph>):null}
  </Modal>
 </Card>;
}
