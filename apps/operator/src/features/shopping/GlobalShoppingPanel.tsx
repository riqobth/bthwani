import {useCallback,useEffect,useRef,useState} from 'react';
import {Alert,Button,Card,Checkbox,Col,Empty,Form,Input,Row,Space,Tag,Typography} from 'antd';
import {
 formatMoney,moneyInputText,parseMoneyInput,parcelQuoteTimeInput,parcelQuoteTimeInstant,
 type productClient,type Session,type ShoppingRequest,type IssueShoppingQuoteInput,
} from '@bthwani/api-client';
import {ShoppingSitesPanel} from './ShoppingSitesPanel';
import {ShoppingPurchaseActions} from './ShoppingPurchaseActions';
import {ShoppingHubReceipts} from './ShoppingHubReceipts';
import {ShoppingGroups} from './ShoppingGroups';
import {ShoppingGroupHub} from './ShoppingGroupHub';
import {OperatorWriteScope} from '../session/OperatorWriteScope';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Props={client:ReturnType<typeof productClient>;session:Session;active:boolean;onUnauthorized:()=>void;onForbidden:()=>void};
type Draft={row:ShoppingRequest;currency:string;product:string;shipping:string;fees:string;local:string;expiry:string;estimate:string;reviewed:boolean};
const labels:Record<string,string>={draft:'بانتظار المراجعة',quoted:'بانتظار العميل',accepted:'مقبول',
 purchasing:'جارٍ الشراء',purchase_unknown:'نتيجة غير محسومة',purchased:'تم الشراء',received_hub:'وصل للمركز',
 grouped_assigned:'أُسند للتوصيل',delivered:'تم التسليم',delivery_unverified:'تسليم سابق غير موثق',
 group_assignment_unverified:'إسناد سابق غير موثق',legacy_delivery_confirmed:'أكد العميل التسليم السابق',
 legacy_hub_unverified:'عهدة المركز مؤكدة، بيانات الطلب تحتاج مراجعة',cancelled:'ملغي'};
function initial(row:ShoppingRequest):Draft {
 const q=row.quote;
 const amount=(n:number|undefined)=>q&&n!==undefined?moneyInputText(n,q.currency)??'':'';
 return {row,currency:q?.currency??'',product:amount(q?.productMinor),shipping:amount(q?.internationalShipMinor),
  fees:amount(q?.dutiesFeesMinor),local:amount(q?.localDeliveryMinor),expiry:parcelQuoteTimeInput(q?.expiresAt),
  estimate:parcelQuoteTimeInput(q?.estimatedDeliveryAt),reviewed:false};
}
export function GlobalShoppingPanel(props:Props){
 return <OperatorWriteScope {...props}>{scope=><Workspace key={scope} scope={scope} {...props}/>}</OperatorWriteScope>;
}
function Workspace({client,session,active,onUnauthorized,onForbidden,scope}:Props & {scope:string}){
 const {handle,capture}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [rows,setRows]=useState<ShoppingRequest[]>([]),[before,setBefore]=useState<number>();
 const [history,setHistory]=useState<(number|undefined)[]>([]);
 const [draft,setDraft]=useState<Draft>(),[notice,setNotice]=useState(''),[busy,setBusy]=useState(false);
 const [loading,setLoading]=useState(false);
 const [fieldErrors,setFieldErrors]=useState<Partial<Record<'currency'|'product'|'shipping'|'fees'|'local'|'expiry'|'estimate'|'reviewed',string>>>({});
 const [denied,setDenied]=useState(false),[pending,setPending]=useState<IssueShoppingQuoteInput>();
 const writing=useRef(false),generation=useRef(0);
 const [groupVersion,setGroupVersion]=useState(0);
 const load=useCallback(async(cursor?:number)=>{
  const result=await client.operatorShoppingRequests(session,cursor);
  return result;
 },[client,session]);
 const refresh=useCallback(async(cursor?:number)=>{
  const n=++generation.current;
  setLoading(true);
  try{
   const data=await load(cursor);
   if(n!==generation.current)return;
   setRows(data);setDenied(false);
  }catch(error){
   if(n!==generation.current)return;
   setRows([]);setDenied(true);handle(error);setNotice('تعذر تحميل طلبات التسوق أو لا تتوفر صلاحية مراجعتها.');
  }finally{
   if(n===generation.current)setLoading(false);
  }
 },[load,handle]);
 useEffect(()=>{
  if(active)void refresh(before);
  return ()=>{generation.current++};
 },[active,before,refresh]);
 function change<K extends keyof Draft>(key:K,value:Draft[K]){
  setDraft(d=>d?{...d,[key]:value}:d);
  if(key!=='row'){
   const field=key as Exclude<keyof Draft,'row'>;
   setFieldErrors(current=>current[field]?{...current,[field]:undefined}:current);
  }
 }
 async function send(input:IssueShoppingQuoteInput,row:ShoppingRequest){
  if(writing.current)return;
  const current=capture();writing.current=true;setBusy(true);setNotice('');
  try{
   await client.issueShoppingQuote(session,row.id,input);
   if(!current())return;
   setPending(undefined);setDraft(undefined);setNotice('تم إصدار العرض للعميل.');
   await refresh(before);
  }catch(error){
   if(!current())return;
   handle(error);
   try{
    const page=await load(before);
    if(!current())return;
    setRows(page);
    const found=page.find(r=>r.id===row.id);
    const q=found?.quote, expected=input.quote;
    const same=q&&q.revision===expected.revision&&q.currency===expected.currency&&
     q.productMinor===expected.productMinor&&q.internationalShipMinor===expected.internationalShipMinor&&
     q.dutiesFeesMinor===expected.dutiesFeesMinor&&q.localDeliveryMinor===expected.localDeliveryMinor&&
     Date.parse(q.expiresAt)===Date.parse(expected.expiresAt)&&!!q.estimatedDeliveryAt&&!!expected.estimatedDeliveryAt&&
     Date.parse(q.estimatedDeliveryAt)===Date.parse(expected.estimatedDeliveryAt);
    if(same){setPending(undefined);setDraft(undefined);setNotice('تم التحقق من إصدار العرض.');}
    else if(found&&found.revision!==input.revision){
     setPending(undefined);setDraft(undefined);setNotice('تغيّر الطلب. راجع العرض الحالي قبل أي إجراء.');
    }else{setPending(input);setNotice('لم تتأكد نتيجة الإصدار. أعد محاولة العرض نفسه أو حدّث الحالة.');}
   }catch{setPending(input);setNotice('تعذر التحقق من نتيجة الإصدار. أعد التحقق قبل المتابعة.');}
  }finally{writing.current=false;if(current())setBusy(false)}
 }
 function prepare(){
  if(!draft||writing.current)return;
  const currency=draft.currency.trim().toUpperCase(),expiresAt=parcelQuoteTimeInstant(draft.expiry),
   estimatedDeliveryAt=parcelQuoteTimeInstant(draft.estimate);
  const product=parseMoneyInput(draft.product,currency),shipping=parseMoneyInput(draft.shipping,currency),
   fees=parseMoneyInput(draft.fees,currency),local=parseMoneyInput(draft.local,currency);
  const errors:typeof fieldErrors={};
  if(!/^[A-Z]{3}$/.test(currency))errors.currency='أدخل رمز عملة مكوّنًا من 3 أحرف (مثل YER أو USD).';
  if(product==null||product<1)errors.product='أدخل تكلفة منتج موجبة.';
  if(shipping==null||shipping<0)errors.shipping='أدخل مبلغ شحن دولي صالحًا (0 أو أكثر).';
  if(fees==null||fees<0)errors.fees='أدخل مبلغ رسوم وضرائب صالحًا (0 أو أكثر).';
  if(local==null||local<0)errors.local='أدخل مبلغ توصيل محلي صالحًا (0 أو أكثر).';
  if(!expiresAt||Date.parse(expiresAt)<=Date.now())errors.expiry='حدد موعد انتهاء عرض في المستقبل بتوقيت اليمن.';
  if(!estimatedDeliveryAt||Date.parse(estimatedDeliveryAt)<=Date.now())errors.estimate='حدد موعد تسليم متوقع في المستقبل بتوقيت اليمن.';
  else if(expiresAt&&Date.parse(estimatedDeliveryAt)<=Date.parse(expiresAt))errors.estimate='يجب أن يكون موعد التسليم المتوقع بعد انتهاء العرض.';
  if(!draft.reviewed)errors.reviewed='أكّد مراجعة التوفر والخيارات والتكاليف قبل الإصدار.';
  if(product!=null&&shipping!=null&&fees!=null&&local!=null&&!Number.isSafeInteger(product+shipping+fees+local)){
   errors.local='مجموع المبالغ يتجاوز الحد الآمن.';
  }
  if(Object.keys(errors).length>0||product==null||shipping==null||fees==null||local==null||expiresAt==null||estimatedDeliveryAt==null){
   setFieldErrors(errors);
   setNotice('راجع الحقول الموضّحة قبل إصدار العرض.');
   return;
  }
  setFieldErrors({});
  const input={revision:draft.row.revision,quote:{revision:(draft.row.quote?.revision??0)+1,currency,
   productMinor:product,internationalShipMinor:shipping,dutiesFeesMinor:fees,localDeliveryMinor:local,expiresAt,estimatedDeliveryAt}};
  void send(input,draft.row);
 }
 function previewTotal(current:Draft){
  const currency=current.currency.trim().toUpperCase();
  if(!/^[A-Z]{3}$/.test(currency))return null;
  const parts=[current.product,current.shipping,current.fees,current.local].map(v=>parseMoneyInput(v,currency));
  if(parts.some(p=>p==null||p<0))return null;
  const total=(parts as number[]).reduce((sum,value)=>sum+value,0);
  return Number.isSafeInteger(total)?formatMoney(total,currency):null;
 }
 function next(cursor:number|undefined,trail:(number|undefined)[]){setHistory(trail);setBefore(cursor)}
 return <Space orientation="vertical" size="middle" style={{width:'100%'}}>
  <ShoppingSitesPanel {...{client,session,active,scope}}/>
  <ShoppingGroups {...{client,session,scope,active,capture,handle}} version={groupVersion} onChanged={async()=>{setGroupVersion(v=>v+1);await refresh(before)}}/>
  <ShoppingGroupHub {...{client,session,scope,active,capture,handle}} version={groupVersion} onChanged={async()=>{setGroupVersion(v=>v+1);await refresh(before)}}/>
  <ShoppingHubReceipts {...{client,session,scope,active,capture,handle}} changeToken={rows.map(r=>`${r.id}:${r.revision}`).join(',')}
   onChanged={()=>refresh(before)}/>
  <Alert type="info" showIcon title="الشراء من المواقع العالمية"
   description="راجع توفر المنتج وأصدر عرضًا مفصلًا. الشراء الخارجي الفعلي غير مفعل."/>
  {notice?<Alert type="info" showIcon title={notice}/>:null}
  <Button loading={loading} disabled={busy} onClick={()=>void refresh(before)}>تحديث الطلبات</Button>
  {denied?<Alert type="warning" title="صلاحية مراجعة التسوق غير متاحة"/>:null}
  {!denied&&!loading&&rows.length===0?<Card><Empty description="لا توجد طلبات تسوق عالمي في هذه الصفحة."/></Card>:null}
  {pending&&draft?<Button disabled={busy} onClick={()=>void send(pending,draft.row)}>إعادة محاولة العرض نفسه</Button>:null}
  {rows.map(row=><Card key={row.id} title={`طلب #${row.id}`} extra={<Tag>{labels[row.state]}</Tag>}>
   <Space orientation="vertical" style={{width:'100%'}}>
    {row.siteName?<Typography.Text>{row.siteName}</Typography.Text>:null}
    <Typography.Text copyable>{row.productUrl}</Typography.Text>
    <Typography.Text>{`الكمية ${row.quantity} · ${row.optionsText}`}</Typography.Text>
    {row.state==='legacy_hub_unverified'?<Alert type="warning" showIcon
     title="العهدة مؤكدة وتحتاج بيانات الطلب للمراجعة"
     description="راجع العرض المقبول وإثبات الشراء والوجهة في السجلات الأصلية قبل السماح بالإسناد."/>:null}
    {row.destination?<Typography.Text>{`منطقة التسليم · ${row.destination.cityName} — ${row.destination.serviceAreaName}`}</Typography.Text>:
     <Alert type="warning" title="يلزم أن يحدد العميل وجهة التسليم قبل إصدار العرض"/>}
    {row.quote?<Typography.Text>{`العرض الحالي · ${formatMoney(row.quote.productMinor+row.quote.internationalShipMinor+
     row.quote.dutiesFeesMinor+row.quote.localDeliveryMinor,row.quote.currency)}`}</Typography.Text>:null}
    {row.destination&&['draft','quoted','accepted'].includes(row.state)&&draft?.row.id!==row.id?
     <Button disabled={busy||!!pending} onClick={()=>{setDraft(initial(row));setFieldErrors({});setNotice('')}}>مراجعة وإصدار عرض</Button>:null}
    <ShoppingPurchaseActions key={`${row.id}:${row.revision}`} {...{client,session,scope,row,capture,handle}}
     disabled={busy||!!draft||!!pending} refresh={()=>refresh(before)}/>
    {draft?.row.id===row.id?<Form layout="vertical" onFinish={prepare} disabled={busy||!!pending}>
     <Row gutter={16}>{([['currency','العملة'],['product','تكلفة المنتج'],['shipping','الشحن الدولي'],['fees','الرسوم والضرائب'],['local','التوصيل المحلي'],['expiry','انتهاء العرض بتوقيت اليمن'],['estimate','التسليم المتوقع بتوقيت اليمن']] as const).map(([key,label])=>
      <Col key={key} xs={24} md={12}><Form.Item label={label} validateStatus={fieldErrors[key]?'error':undefined} help={fieldErrors[key]}><Input aria-label={label} type={key==='expiry'||key==='estimate'?'datetime-local':'text'}
       value={draft[key]} onChange={e=>change(key,e.target.value)}/></Form.Item></Col>)}</Row>
     {previewTotal(draft)?<Alert type="info" showIcon style={{marginBottom:12}} title={`الإجمالي المتوقع للعرض: ${previewTotal(draft)}`}/>:null}
     <Form.Item validateStatus={fieldErrors.reviewed?'error':undefined} help={fieldErrors.reviewed}>
      <Checkbox checked={draft.reviewed} onChange={e=>change('reviewed',e.target.checked)}>راجعت توفر المنتج والخيارات والتكاليف</Checkbox>
     </Form.Item>
     <Space><Button type="primary" htmlType="submit">إصدار العرض</Button>
      <Button onClick={()=>{setDraft(undefined);setFieldErrors({})}}>إغلاق</Button></Space>
    </Form>:null}
   </Space>
  </Card>)}
  {rows.length===50?<Button disabled={busy||!!pending} onClick={()=>next(rows.at(-1)?.id,[...history,before])}>الصفحة التالية</Button>:null}
  {history.length?<Button disabled={busy||!!pending} onClick={()=>next(history.at(-1),history.slice(0,-1))}>الصفحة السابقة</Button>:null}
 </Space>;
}
