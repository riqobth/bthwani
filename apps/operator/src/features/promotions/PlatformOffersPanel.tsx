import {useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Form,Input,InputNumber,Select,Space,Tag,Typography} from 'antd';
import {formatMoney,ServiceError,type PlatformOfferInput,type PlatformOfferState,type productClient,type Session} from '@bthwani/api-client';
import {OperatorWriteScope} from '../session/OperatorWriteScope';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Props={client:ReturnType<typeof productClient>;session:Session;onUnauthorized:()=>void;onForbidden:()=>void};
type Command={storeId:number;kind:'propose';input:PlatformOfferInput}|{storeId:number;kind:'act';versionId:string;requestId:string;enable:boolean};
type Draft={code:string;title:string;discountType:'fixed_minor'|'percent_bps';discountValue:number;currency:string;minSubtotalMinor:number;budgetMinor:number;startsAt:string;endsAt:string};
const labels={proposed:'بانتظار موافقة المتجر',consented:'بانتظار التفعيل',active:'مفعّل',revoked:'ملغى',owner_changed:'تغيرت الملكية'};
export function PlatformOffersPanel(props:Props){
 return <OperatorWriteScope {...props} active>{scope=><Workspace {...props} scope={scope}/>}</OperatorWriteScope>;
}
function Workspace({client,session,scope,onUnauthorized,onForbidden}:Props&{scope:string}){
 const {handle}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [stores,setStores]=useState<{id:number;name:string}[]>([]),[store,setStore]=useState<number>();
 const [state,setState]=useState<PlatformOfferState|null>(null),[pending,setPending]=useState<Command|null>(null);
 const [review,setReview]=useState<Command|null>(null),[message,setMessage]=useState(''),[busy,setBusy]=useState(false);
 const [form]=Form.useForm<Draft>();
 const lock=useRef(false),generation=useRef(0);
 const key='bthwani.operator.platform-offer.v1.'+scope;
 useEffect(()=>{
  let live=true;
  try{const raw=localStorage.getItem(key);if(raw){const cmd=JSON.parse(raw) as Command;setPending(cmd);setStore(cmd.storeId)}}catch{setMessage('تعذر قراءة الطلب المحفوظ.')}
  void client.operatorPublishedStores(session).then(rows=>{if(live)setStores(rows.map(({id,name})=>({id,name})))},e=>{if(live){handle(e);setMessage('تعذر تحميل المتاجر.')}});
  return()=>{live=false;generation.current++};
 },[client,session,key,handle]);
 useEffect(()=>{
  const n=++generation.current;setState(null);
  if(!store)return;
  setBusy(true);
  void client.operatorPlatformOffers(session,store).then(s=>{if(n===generation.current)setState(s)},e=>{
   if(n===generation.current){handle(e);setMessage('تعذر تحميل العروض.')}
  }).finally(()=>{if(n===generation.current)setBusy(false)});
  return()=>{generation.current++};
 },[client,session,store,handle]);
 async function run(cmd:Command){
  if(lock.current)return;
  lock.current=true;setBusy(true);setReview(null);setMessage('');
  try{
   localStorage.setItem(key,JSON.stringify(cmd));setPending(cmd);
   if(cmd.kind==='propose')await client.proposePlatformOffer(session,cmd.storeId,cmd.input);
   else await client.actPlatformOffer(session,cmd.versionId,{requestId:cmd.requestId,enable:cmd.enable});
   localStorage.removeItem(key);setPending(null);setMessage('تم تسجيل الإجراء.');
   if(cmd.kind==='propose')form.resetFields();
  }catch(e){
   handle(e);
   if(e instanceof ServiceError&&[400,409].includes(e.status)){
    localStorage.removeItem(key);setPending(null);setMessage('رُفض الطلب. راجع شروط العرض والحالة الحالية.');
   }else setMessage('لم تتأكد النتيجة. راجع الحالة أو أعد إرسال الطلب نفسه.');
  }
  try{setState(await client.operatorPlatformOffers(session,cmd.storeId))}catch(e){handle(e);setState(null)}
  finally{lock.current=false;setBusy(false)}
 }
 function propose(v:Draft){
  if(!store||pending)return;
  const starts=new Date(v.startsAt),ends=new Date(v.endsAt);
  if(!Number.isFinite(starts.valueOf())||!Number.isFinite(ends.valueOf())||ends<=starts||ends<=new Date()){
   setMessage('راجع فترة العرض.');return;
  }
  setReview({kind:'propose',storeId:store,input:{...v,requestId:crypto.randomUUID(),startsAt:starts.toISOString(),endsAt:ends.toISOString()}});
 }
 function action(versionId:string,enable:boolean){if(store&&!pending)setReview({kind:'act',storeId:store,versionId,enable,requestId:crypto.randomUUID()})}
 return <Card title="عروض الطلب الأول بتمويل المنصة">
  <Space direction="vertical" size="middle" style={{width:'100%'}}>
   <Typography.Text type="secondary">عروض تجريبية للاستلام والدفع بالمحفظة. يوافق مالك المتجر ثم تفعّلها المنصة.</Typography.Text>
   <Select aria-label="المتجر" placeholder="اختر المتجر" showSearch optionFilterProp="label" value={store} disabled={busy||!!pending}
    options={stores.map(s=>({value:s.id,label:s.name}))} onChange={v=>{setStore(v);setMessage('');setReview(null)}} style={{width:'100%'}}/>
   {message?<Alert type="info" showIcon title={message}/>:null}
   {pending?<Alert type="warning" showIcon title="يوجد إجراء محفوظ لم تتأكد نتيجته" description={<Space>
    <Button disabled={busy} onClick={()=>void run(pending)}>إعادة إرسال الطلب نفسه</Button>
   </Space>}/>:null}
   {state?.versions.map(v=><Card key={v.versionId} size="small" title={v.title}>
    <Space direction="vertical">
     <Tag>{labels[v.state]}</Tag><Typography.Text>{v.code} · {v.discountType==='fixed_minor'?formatMoney(v.discountValue,v.currency):v.discountValue/100+'%'}</Typography.Text>
     <Typography.Text>الحد الأدنى {formatMoney(v.minSubtotalMinor,v.currency)} · الميزانية {formatMoney(v.budgetMinor,v.currency)} · المستخدم {formatMoney(v.spentMinor,v.currency)}</Typography.Text>
     <Typography.Text type="secondary">{new Date(v.startsAt).toLocaleString('ar')} – {new Date(v.endsAt).toLocaleString('ar')}</Typography.Text>
     {v.state==='consented'||v.state==='active'?<Button disabled={busy||!!pending} onClick={()=>action(v.versionId,v.state==='consented')}>
      {v.state==='consented'?'مراجعة التفعيل':'مراجعة الإلغاء'}</Button>:null}
    </Space>
   </Card>)}
   {state?.versions.length===0?<Typography.Text>لا توجد عروض لهذا المتجر.</Typography.Text>:null}
   {state&&!pending?<Form form={form} layout="vertical" onFinish={propose} disabled={busy}
    initialValues={{discountType:'fixed_minor',currency:'YER',minSubtotalMinor:0}}>
    <Form.Item name="title" label="اسم العرض" rules={[{required:true,max:80}]}><Input maxLength={80}/></Form.Item>
    <Form.Item name="code" label="رمز العرض" rules={[{required:true,pattern:/^[A-Z0-9_-]{3,32}$/}]}><Input/></Form.Item>
    <Form.Item name="discountType" label="نوع الخصم"><Select options={[{value:'fixed_minor',label:'مبلغ بالوحدة الصغرى'},{value:'percent_bps',label:'نسبة بالنقاط الأساسية'}]}/></Form.Item>
    <Form.Item name="discountValue" label="قيمة الخصم" rules={[{required:true}]}><InputNumber min={1} precision={0}/></Form.Item>
    <Form.Item name="currency" label="العملة" rules={[{required:true,pattern:/^[A-Z]{3}$/}]}><Input maxLength={3}/></Form.Item>
    <Form.Item name="minSubtotalMinor" label="الحد الأدنى بالوحدة الصغرى" rules={[{required:true}]}><InputNumber min={0} precision={0}/></Form.Item>
    <Form.Item name="budgetMinor" label="الميزانية بالوحدة الصغرى" rules={[{required:true}]}><InputNumber min={1} precision={0}/></Form.Item>
    <Form.Item name="startsAt" label="بداية العرض" rules={[{required:true}]}><Input type="datetime-local"/></Form.Item>
    <Form.Item name="endsAt" label="نهاية العرض" rules={[{required:true}]}><Input type="datetime-local"/></Form.Item>
    <Button htmlType="submit">مراجعة المقترح</Button>
   </Form>:null}
   {review?<Alert type="warning" showIcon title={review.kind==='propose'?`تقديم عرض ${review.input.title} بميزانية ${formatMoney(review.input.budgetMinor,review.input.currency)}؟`:review.enable?'تفعيل العرض لهذا المتجر؟':'إلغاء العرض وإيقاف استخدامه؟'}
    description={<Space><Button type="primary" onClick={()=>void run(review)}>تأكيد</Button><Button onClick={()=>setReview(null)}>رجوع</Button></Space>}/>:null}
  </Space>
 </Card>;
}
