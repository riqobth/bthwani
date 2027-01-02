import {useEffect,useMemo,useRef,useState} from 'react';
import {Alert,Button,Card,Descriptions,Drawer,Form,Input,Select,Space,Table,Tag,Typography} from 'antd';
import {useLocation,useSearchParams} from 'react-router';
import {ServiceError,formatMoney,parseIntegerInput,type OperatorOrderMonitorFilters,
 type OperatorOrderMonitorRow,type OperatorOrderMonitorPage,type productClient,type Session} from '@bthwani/api-client';
import {ArrivalEscalations} from './ArrivalEscalations';
import {OrderItemsContext} from './OrderItemsContext';
import {OrderSafetyControls} from './OrderSafetyControls';
import {OrderAttentionStatus} from './OrderAttentionStatus';
import {OrderCancellationPolicyContext} from './OrderCancellationPolicyContext';
import {OrderSupportContext} from './OrderSupportContext';
import {PeakDispatchAssignment} from './PeakDispatchAssignment';
import {DispatchRadiusPanel} from './DispatchRadiusPanel';
import {useOperatorScopedAccess} from '../session/useOperatorScopedAccess';

type Props={client:ReturnType<typeof productClient>;session:Session;mode:'orders'|'dispatch';active:boolean;
 onNavigate:(key:string,id?:number)=>void;onUnauthorized:()=>void;onForbidden:()=>void};
const statuses=['pending','accepted','ready','completed','cancelled','rejected'] as const;
const stages=['all','unassigned','offered','expired','assigned','authorized','picked_up','delivered','returned'] as const;
const labels:Record<string,string>={pending:'بانتظار القبول',accepted:'قيد التحضير',ready:'جاهز',completed:'مكتمل',
 cancelled:'ملغي',rejected:'مرفوض',all:'كل مراحل التوصيل',unassigned:'دون كابتن',offered:'عرض متاح',
 expired:'انتهى العرض',assigned:'مسند',authorized:'مصرح بالاستلام',picked_up:'في الحيازة',delivered:'تم التسليم',returned:'أُعيد إلى المتجر'};
const paymentLabels:Record<string,string>={unpaid:'غير مدفوع',not_required:'لا يتطلب دفعًا',held:'محجوز',
 released:'أُفرج عنه',settled:'تمت التسوية',cash_collected:'تم تحصيل النقد',cash_handed_over:'تم تسليم النقد',cash_due:'نقد مستحق'};
type Fields={orderId?:string;storeId?:string;status?:string;stage?:string};
const date=(v:string)=>new Intl.DateTimeFormat('ar',{timeZone:'Asia/Aden',dateStyle:'medium',timeStyle:'short'}).format(new Date(v));

function filtersFromQuery(query:string,mode:Props['mode']):OperatorOrderMonitorFilters|null {
 const p=new URLSearchParams(query), f:OperatorOrderMonitorFilters={};
 for(const key of ['orderId','storeId'] as const){
  const value=p.get(key);
  if(value!==null){const id=parseIntegerInput(value,1,Number.MAX_SAFE_INTEGER);if(id===null)return null;f[key]=id}
 }
 const status=p.get('status'),stage=p.get('stage');
 if(status!==null){if(!statuses.some(x=>x===status))return null;f.status=status as typeof statuses[number]}
 if(stage!==null&&!stages.some(x=>x===stage))return null;
 if(stage!==null||mode==='dispatch')f.stage=(stage??'all') as typeof stages[number];
 return f;
}
// Public ratings are read from Discovery only when a detail is opened.
// An unavailable rating must never be presented as a zero rating.
function StoreRating({client,id}:{client:Props['client'];id:number}){
 const [rating,setRating]=useState<{count:number;total:number}|null>(null);
 const [failed,setFailed]=useState(false);
 const [readAt,setReadAt]=useState<string>();
 const [attempt,setAttempt]=useState(0);
 useEffect(()=>{
  void attempt;
  let active=true;setRating(null);setFailed(false);
  void client.storeRating(id).then(value=>{if(active){setRating(value);setReadAt(new Date().toISOString())}},()=>{if(active)setFailed(true)});
  return ()=>{active=false};
 },[client,id,attempt]);
 if(failed)return <Space>غير متاح <Button size="small" onClick={()=>setAttempt(n=>n+1)}>إعادة المحاولة</Button></Space>;
 if(!rating)return <span role="status">جارٍ التحميل…</span>;
 if(!rating.count)return <>لا توجد تقييمات منشورة</>;
 return <Space orientation="vertical" size={0}><span>{new Intl.NumberFormat('ar',{maximumFractionDigits:1}).format(rating.total/rating.count)} من 5 · {rating.count} تقييم</span>
  {readAt?<Typography.Text type="secondary">آخر قراءة {date(readAt)}</Typography.Text>:null}</Space>;
}
export function OrderMonitor({client,session,mode,active,onNavigate,onUnauthorized,onForbidden}:Props){
 const {handle:handleScopedError}=useOperatorScopedAccess(client,session,onUnauthorized,onForbidden);
 const [params,setParams]=useSearchParams();
 const location=useLocation();
 const openedLocation=useRef<string|undefined>(undefined);
 const query=params.toString();
 const filters=useMemo(()=>filtersFromQuery(query,mode),[query,mode]);
 const [form]=Form.useForm<Fields>();
 const [page,setPage]=useState<OperatorOrderMonitorPage|null>(null);
 const [paging,setPaging]=useState<{query:string;cursors:number[]}>({query,cursors:[]});
 const cursors=paging.query===query?paging.cursors:[];
 const before=cursors.at(-1);
 const [selected,setSelected]=useState<OperatorOrderMonitorRow|null>(null);
 const [loading,setLoading]=useState(false);
 const [error,setError]=useState('');
 const [revision,setRevision]=useState(0);
 const [detailRevision,setDetailRevision]=useState(0);
 const [detailRefreshing,setDetailRefreshing]=useState(false);
 const [detailError,setDetailError]=useState('');
 const detailRequest=useRef(0);
 const listNeedsRefresh=useRef(false);
 function closeDetails(){
  setSelected(null);
  if(listNeedsRefresh.current){listNeedsRefresh.current=false;setRevision(n=>n+1)}
 }
 const selectedId=selected?.id;
 useEffect(()=>{
  void active;void selectedId;
  setDetailRefreshing(false);setDetailError('');
  return ()=>{detailRequest.current++};
 },[selectedId,active]);
 async function refreshDetails(){
  if(selectedId===undefined||detailRefreshing)return;
  const request=++detailRequest.current;
  listNeedsRefresh.current=true;
  setDetailRefreshing(true);setDetailError('');
  try{
   const result=await client.operatorOrderMonitor(session,{orderId:selectedId});
   if(request!==detailRequest.current)return;
   const row=result.items.find(item=>item.id===selectedId);
   if(!row){setDetailError('لم يعد الطلب متاحًا. المعروض من القراءة السابقة. حدّث القائمة للتحقق.');return}
   setSelected(row);setDetailRevision(n=>n+1);
  }catch(err){
   if(request!==detailRequest.current)return;
   if(err instanceof ServiceError&&(err.status===401||err.status===403)){
    handleScopedError(err);
    if(err.status===403)setDetailError('لا تتوفر صلاحية عرض تفاصيل الطلب لهذا الحساب.');
    return;
   }
   setDetailError('تعذر تحديث الطلب. المعروض من القراءة السابقة.');
  }finally{
   if(request===detailRequest.current)setDetailRefreshing(false);
  }
 }

 useEffect(()=>{
  if(active)form.setFieldsValue({orderId:params.get('orderId')??'',storeId:params.get('storeId')??'',
   status:params.get('status')??undefined,stage:params.get('stage')??(mode==='dispatch'?'all':undefined)});
 },[active,form,params,mode]);
 // biome-ignore lint/correctness/useExhaustiveDependencies: revision requests a new read.
 useEffect(()=>{
  if(!active){openedLocation.current=undefined;setSelected(null);return}
  let current=true;
  listNeedsRefresh.current=false;
  setSelected(null);setPage(null);setError('');
  if(!filters){setLoading(false);setError('مرشحات البحث غير صالحة.');return}
  setLoading(true);
  void client.operatorOrderMonitor(session,{...filters,...(before===undefined?{}:{before})}).then(data=>{
   if(current){
    setPage(data);
    if(params.get('open')==='1'&&filters.orderId!==undefined&&openedLocation.current!==location.key){
     const match=data.items.find(row=>row.id===filters.orderId);
     if(match){openedLocation.current=location.key;setSelected(match)}
    }
   }
  },e=>{
   if(!current)return;
   if(e instanceof ServiceError&&(e.status===401||e.status===403)){
    handleScopedError(e);
    if(e.status===403)setError('لا تتوفر صلاحية متابعة الطلبات لهذا الحساب.');
    return;
   }
   setError('تعذر تحميل متابعة الطلبات.');
  }).finally(()=>{if(current)setLoading(false)});
  return ()=>{current=false};
 },[active,client,session,filters,before,revision,handleScopedError,params,location.key]);
 function submit(values:Fields){
  const next=new URLSearchParams();
  for(const key of ['orderId','storeId'] as const){
   if(values[key]?.trim()){
    const id=parseIntegerInput(values[key]??'',1,Number.MAX_SAFE_INTEGER);
    if(id===null){form.setFields([{name:key,errors:['أدخل رقمًا صحيحًا صالحًا.']}]);return}
    next.set(key,String(id));
   }
  }
  if(values.status)next.set('status',values.status);
  if(values.stage&&(mode==='orders'||values.stage!=='all'))next.set('stage',values.stage);
  setPaging({query:next.toString(),cursors:[]});setParams(next);
 }
 const quickFilters=[
  {label:'بانتظار قبول المتجر',status:'pending'},
  {label:'جاهزة دون كابتن',status:'ready',stage:'unassigned'},
  {label:'عروض توصيل منتهية',status:'ready',stage:'expired'},
 ] as const;
 function applyQuickFilter(filter:typeof quickFilters[number]){
  const next=new URLSearchParams({status:filter.status});
  if('stage' in filter)next.set('stage',filter.stage);
  setPaging({query:next.toString(),cursors:[]});setParams(next);
 }
 const openDispatch=(row:OperatorOrderMonitorRow)=>{setSelected(null);onNavigate('dispatch-monitor',row.id)};
 const columns=[
  {title:'الطلب',dataIndex:'id',render:(id:number)=><Typography.Text strong>#{id}</Typography.Text>},
  {title:'المتجر',dataIndex:'storeName'},
  {title:'الحالة',dataIndex:'status',render:(s:string)=><Tag>{labels[s]??s}</Tag>},
  {title:'التوصيل',render:(_:unknown,r:OperatorOrderMonitorRow)=>r.handoverMethod==='pickup'?'استلام من المتجر':
   r.handoverMethod==='delivery'?(labels[r.deliveryStage??'unassigned']??'دون كابتن'):'غير محدد'},
  {title:'المبلغ',render:(_:unknown,r:OperatorOrderMonitorRow)=>formatMoney(r.totalMinor,r.currency)},
  {title:'الإجراء',render:(_:unknown,r:OperatorOrderMonitorRow)=><Button onClick={()=>setSelected(r)}>التفاصيل</Button>},
 ];
 return <Card title={mode==='dispatch'?'سجل التوصيل':'قائمة الطلبات'}>
  {mode==='dispatch'?<ArrivalEscalations client={client} session={session} active={active} onNavigate={onNavigate} onUnauthorized={onUnauthorized}/>:null}
  <Space orientation="vertical" size="middle" style={{width:'100%'}}>
   {mode==='orders'?<Space wrap role="group" aria-label="متابعة سريعة">
    {quickFilters.map(filter=><Button key={filter.label}
     aria-pressed={params.get('status')===filter.status&&params.get('stage')===('stage' in filter?filter.stage:null)&&!params.has('orderId')&&!params.has('storeId')}
     onClick={()=>applyQuickFilter(filter)}>{filter.label}</Button>)}
   </Space>:null}
   <Form form={form} layout="inline" onFinish={submit} style={{gap:12,flexWrap:'wrap'}}>
    <Form.Item name="orderId" label="رقم الطلب"><Input inputMode="numeric" allowClear style={{width:110}}/></Form.Item>
    <Form.Item name="storeId" label="رقم المتجر"><Input inputMode="numeric" allowClear style={{width:110}}/></Form.Item>
    <Form.Item name="status" label="الحالة"><Select allowClear placeholder="كل الحالات" style={{width:150}}
     options={statuses.map(value=>({value,label:labels[value]}))}/></Form.Item>
    {<Form.Item name="stage" label="مرحلة التوصيل"><Select allowClear={mode==='orders'} placeholder="كل الطلبات" style={{width:160}}
     options={stages.map(value=>({value,label:labels[value]}))}/></Form.Item>}
    <Button type="primary" htmlType="submit">بحث</Button>
    <Button onClick={()=>{setPaging({query:'',cursors:[]});setParams({});form.resetFields()}}>مسح المرشحات</Button>
   </Form>
   {error?<Alert type="warning" showIcon title={error} action={<Button onClick={()=>setRevision(n=>n+1)}>إعادة المحاولة</Button>}/>:null}
   {!error?<Table<OperatorOrderMonitorRow> rowKey="id" columns={columns} dataSource={page?.items??[]} loading={loading}
    pagination={false} scroll={{x:750}} locale={{emptyText:'لا توجد طلبات مطابقة'}}/>:null}
   <Space>
    <Button disabled={loading||!cursors.length} onClick={()=>setPaging({query,cursors:cursors.slice(0,-1)})}>السابق</Button>
    <Button disabled={loading||!page?.more} onClick={()=>{const last=page?.items.at(-1);if(last)setPaging({query,cursors:[...cursors,last.id]})}}>التالي</Button>
    <Button aria-label="تحديث" aria-busy={loading} disabled={loading} loading={loading} onClick={()=>setRevision(n=>n+1)}>تحديث</Button>
   </Space>
  </Space>
  <Drawer title={selected?'الطلب #'+selected.id:'تفاصيل الطلب'} open={selected!==null} onClose={closeDetails} destroyOnHidden>
   {selected?<Space orientation="vertical" style={{width:'100%'}}>
    <Button aria-label="تحديث تفاصيل الطلب" loading={detailRefreshing} disabled={detailRefreshing}
     onClick={()=>void refreshDetails()}>تحديث التفاصيل</Button>
    {detailError?<Alert type="warning" showIcon title={detailError}/>:null}
    <Descriptions column={1} items={[
     {key:'store',label:'المتجر',children: selected.storeName+' · #'+selected.storeId},
     {key:'rating',label:'تقييم المتجر الحالي',children:<StoreRating key={selected.storeId+':'+detailRevision} client={client} id={selected.storeId}/>},
     {key:'status',label:'الحالة',children:labels[selected.status]??selected.status},
     {key:'date',label:'تاريخ الإنشاء',children:date(selected.createdAt)},
     {key:'total',label:'المبلغ',children:formatMoney(selected.totalMinor,selected.currency)},
     {key:'payment',label:'حالة الدفع',children:selected.paymentSplit?
       {unpaid:'بانتظار حجز المحفظة',wallet_held:'المحفظة محجوزة والنقد مستحق',cash_collected:'تم تحصيل النقد',settled:'تمت التسوية',released:'أُعيدت حصة المحفظة'}[selected.paymentSplit.state]??selected.paymentSplit.state:
       selected.paymentStatus?(paymentLabels[selected.paymentStatus]??selected.paymentStatus):'غير متاحة'},
     ...(selected.paymentSplit?[{key:'wallet',label:'حصة المحفظة',children:formatMoney(selected.paymentSplit.walletMinor,selected.currency)},
      {key:'cash',label:'حصة النقد',children:formatMoney(selected.paymentSplit.cashMinor,selected.currency)}]:[]),
     {key:'method',label:'طريقة التسليم',children:selected.handoverMethod==='delivery'?'توصيل':selected.handoverMethod==='pickup'?'استلام من المتجر':'غير محدد'},
     ...(selected.handoverMethod==='delivery'?[{key:'stage',label:'مرحلة التوصيل',children:labels[selected.deliveryStage??'unassigned']??(selected.deliveryStage??'unassigned')},
      {key:'captain',label:'الكابتن',children:selected.captainId?'#'+selected.captainId:'غير مسند'}]:[]),
    ]}/>
    {!detailError&&!detailRefreshing?
     <OrderSafetyControls key={selected.id+':safety'} client={client} session={session} orderId={selected.id}
      returned={selected.deliveryStage==='returned'} canHold={['pending','accepted','ready'].includes(selected.status)}
      onUnauthorized={onUnauthorized} onForbidden={onForbidden} onChanged={()=>{void refreshDetails()}}/>:null}
    {!detailError&&!detailRefreshing?<OrderAttentionStatus key={selected.id+':'+detailRevision} client={client}
     session={session} orderId={selected.id} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>:null}
    {!detailError&&!detailRefreshing?<OrderCancellationPolicyContext key={'cancellation:'+selected.id+':'+detailRevision}
     client={client} session={session} orderId={selected.id} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>:null}
    <OrderItemsContext key={selected.id+':'+detailRevision} client={client} session={session} orderId={selected.id}
     currency={selected.currency} onUnauthorized={onUnauthorized}/>
    {!detailError&&!detailRefreshing&&selected.status==='ready'&&selected.handoverMethod==='delivery'&&
     (!selected.deliveryStage||selected.deliveryStage==='unassigned'||selected.deliveryStage==='offered'||selected.deliveryStage==='expired')?
     <PeakDispatchAssignment key={selected.id+':'+selected.revision} client={client} session={session}
      orderId={selected.id} revision={selected.revision}
      onAssigned={()=>{setRevision(n=>n+1);void refreshDetails()}}
      onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>:null}
    {!detailError&&!detailRefreshing&&selected.status==='ready'&&selected.handoverMethod==='delivery'&&
     selected.deliveryStage==='offered'?
     <DispatchRadiusPanel key={'ring:'+selected.id} client={client} session={session}
      orderId={selected.id} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>:null}
    {!detailError&&!detailRefreshing&&mode==='orders'?<OrderSupportContext key={selected.id+':'+detailRevision} client={client} session={session} orderId={selected.id}
     onUnauthorized={onUnauthorized} onOpenCase={id=>{setSelected(null);onNavigate('support',id)}}/>:null}
    {!detailError&&!detailRefreshing&&selected.captainId?<Button onClick={()=>{setSelected(null);onNavigate('captains',selected.captainId??undefined)}}>عرض حساب الكابتن</Button>:null}
    {!detailError&&!detailRefreshing&&mode==='orders'&&selected.status==='completed'?<Button onClick={()=>{setSelected(null);onNavigate('ledger',selected.id)}}>مراجعة تسوية الطلب</Button>:null}
    {!detailError&&!detailRefreshing&&mode==='orders'&&selected.handoverMethod==='delivery'?<Button onClick={()=>openDispatch(selected)}>عرض متابعة التوصيل</Button>:null}
   </Space>:null}
  </Drawer>
 </Card>;
}
