import {formatProductDateTime} from '@bthwani/ui/shared/product-date-time';
import {useEffect,useRef,useState} from 'react';
import {Button,Card,Empty,Grid,Input,Skeleton,Space,Table,Tag,Typography,Alert} from 'antd';
import type {ColumnsType} from 'antd/es/table';
import {formatMoney,type StoreSubmission,type productClient,type Session,type OperatorOrderMonitorFilters} from '@bthwani/api-client';
import {spacing} from '@bthwani/design-system';
import {OperatorIcon} from '../../ui/OperatorIcon';
import {OrderAttention} from './OrderAttention';
import {ShoppingAttention} from './ShoppingAttention';
import type {OperatorSectionView} from '../../ui/operator-destination';
import {matchesSearch,searchText} from '@bthwani/ui/shared/search-text';

type Client=ReturnType<typeof productClient>;
type Orders=Awaited<ReturnType<Client['operatorUnsettledOrders']>>;
type Cases=Awaited<ReturnType<Client['supportCases']>>;
export function OperationsOverview({client,session,submissions,loading,queueFailed,onNavigate,onReload,storeTarget,active,onUnauthorized,onForbidden}:{
 client:Client;session:Session;submissions:StoreSubmission[];loading:boolean;queueFailed:boolean;
 onNavigate:(key:string,id?:number,storeId?:number,status?:OperatorOrderMonitorFilters['status'],view?:OperatorSectionView)=>void;
 onReload:()=>Promise<void>;storeTarget?:{id:number};active:boolean;onUnauthorized:()=>void;onForbidden:()=>void;
}){
 const screens=Grid.useBreakpoint();
 const [query,setQuery]=useState('');
 const [exactStore,setExactStore]=useState<number>();
 const [filter,setFilter]=useState<'orders'|'stores'>('orders');
 const filterChosen=useRef(false);
 const [orders,setOrders]=useState<Orders|null>(null);
 const [ordersReadAt,setOrdersReadAt]=useState<Date|null>(null);
 const [cases,setCases]=useState<Cases|null>();
 const [captains,setCaptains]=useState<number|null>();
 const [newCaptainJoins,setNewCaptainJoins]=useState<number|null>();
 const [activeParcels,setActiveParcels]=useState<number|null>();
 const [activeRides,setActiveRides]=useState<number|null>();
 const [publishedBanners,setPublishedBanners]=useState<number|null>();
 const [refresh,setRefresh]=useState(0);
 const [reading,setReading]=useState(true);
 // biome-ignore lint/correctness/useExhaustiveDependencies: refresh requests a new server read.
 useEffect(()=>{
  let current=true;
  setReading(true);setCases(undefined);setCaptains(undefined);setNewCaptainJoins(undefined);setActiveParcels(undefined);
  setActiveRides(undefined);setPublishedBanners(undefined);
  void client.operatorUnsettledOrders(session).then(o=>{
   if(current){setOrders(o);setOrdersReadAt(new Date());setReading(false)}
  },()=>{if(current){setOrders(null);setOrdersReadAt(null);setReading(false)}});
  void client.supportCases(session,true,undefined,'open').then(s=>{if(current)setCases(s)},()=>{if(current)setCases(null)});
  void client.operatorCaptains(session).then(c=>{if(current)setCaptains(c.filter(x=>x.active).length)},()=>{if(current)setCaptains(null)});
  void client.operatorCaptainJoinRequests(session,'new',100).then(j=>{if(current)setNewCaptainJoins(j.length)},()=>{if(current)setNewCaptainJoins(null)});
  void client.operatorParcels(session).then(p=>{if(current)setActiveParcels(p.filter(x=>x.status!=='delivered'&&x.status!=='cancelled').length)},()=>{if(current)setActiveParcels(null)});
  void client.operatorRides(session).then(r=>{if(current)setActiveRides(r.filter(x=>x.status!=='completed'&&x.status!=='cancelled').length)},()=>{if(current)setActiveRides(null)});
  void client.operatorBanners(session).then(b=>{if(current)setPublishedBanners(b.filter(x=>x.status==='published').length)},()=>{if(current)setPublishedBanners(null)});
  return ()=>{current=false};
 },[client,session,refresh]);
 useEffect(()=>{
  setExactStore(storeTarget?.id);
  setQuery(storeTarget?String(storeTarget.id):'');
  if(storeTarget){filterChosen.current=true;setFilter('stores')}
 },[storeTarget]);
 // Choose a useful first queue once, without moving an operator who has started work.
 useEffect(()=>{
  if(filterChosen.current||reading||loading||orders===null||queueFailed)return;
  filterChosen.current=true;
  if(orders.length===0&&submissions.length>0)setFilter('stores');
 },[reading,loading,orders,queueFailed,submissions]);
 function reload(){setRefresh(v=>v+1);void onReload()}
 function changeQuery(value:string){filterChosen.current=true;setExactStore(undefined);setQuery(value)}
 const q=searchText(query);
 const storeRows=submissions.filter(s=>exactStore!==undefined?s.id===exactStore:!q||matchesSearch(q,[s.id,s.name,s.city,s.activity]));
 const orderRows=(orders??[]).filter(o=>!q||matchesSearch(q,[o.orderId,o.storeId]))
  .sort((a,b)=>Number(b.commissionBps===null)-Number(a.commissionBps===null)||a.orderId-b.orderId);
 const missingTerms=orders?.filter(order=>order.commissionBps===null).length;
 const failed=(!reading&&orders===null)||[cases,captains,newCaptainJoins,activeParcels,activeRides,publishedBanners].some(value=>value===null);
 const metrics=[
  {label:'طلبات بانتظار التسوية',value:reading?undefined:orders?.length??null,icon:'ledger',target:'ledger',view:undefined},
  {label:'متاجر بانتظار المراجعة',value:loading?undefined:queueFailed?null:submissions.length,icon:'stores',target:'stores',view:undefined},
  {label:'حسابات كباتن نشطة',value:captains,icon:'captains',target:'captains',view:undefined},
  {label:'حالات دعم مفتوحة',value:cases?cases.items.length+(cases.more?'+':''):cases,icon:'support',target:'support',view:undefined},
  {label:'طلبات انضمام كباتن جديدة',value:newCaptainJoins,icon:'captains',target:'captains',view:'joining' as const},
  {label:'طلبات وصل لي نشطة',value:activeParcels,icon:'catalog',target:'logistics',view:undefined},
  {label:'رحلات ركاب نشطة',value:activeRides,icon:'geography',target:'mobility',view:undefined},
  {label:'لافتات واجهة منشورة',value:publishedBanners,icon:'overview',target:'content-banners',view:undefined},
 ] as const;
 const orderColumns:ColumnsType<Orders[number]>=[
  {title:'رقم الطلب',dataIndex:'orderId',render:id=><Typography.Text strong>#{id}</Typography.Text>},
  {title:'المتجر',dataIndex:'storeId',render:id=><span><OperatorIcon name="stores" size={16}/> #{id}</span>},
  {title:'المبلغ',render:(_,order)=>formatMoney(order.totalMinor,order.currency)},
  {title:'الحالة',render:(_,order)=>order.commissionBps===null
   ?<Tag color="error">شروط العمولة تحتاج مطابقة</Tag>:<Tag color="warning">بانتظار التسوية</Tag>},
  {title:'الإجراء',render:(_,order)=> <Button size="small" onClick={()=>onNavigate('ledger',order.orderId)}>عرض الدفتر</Button>},
 ];
 const storeColumns:ColumnsType<StoreSubmission>=[
  {title:'المتجر',dataIndex:'name',render:(name,s)=><div><Typography.Text strong>{name}</Typography.Text><div>{s.city}</div></div>},
  {title:'رقم المتجر',dataIndex:'id',render:id=>'#'+id},
  {title:'الحالة',render:()=> <Tag color="warning">بانتظار المراجعة</Tag>},
  {title:'الإجراء',render:(_,s)=> <Button size="small" onClick={()=>onNavigate('stores',s.id)}>عرض المتجر</Button>},
 ];
 const compactWork=(filter==='orders'?reading:loading)?<Skeleton active paragraph={{rows:2}}/>:
  !(filter==='orders'?orderRows.length:storeRows.length)?<Empty description={q?'لا توجد نتائج':filter==='orders'?'لا توجد طلبات بانتظار التسوية':'لا توجد متاجر بانتظار المراجعة'}/>:
  <div className="operator-work-list">
   {filter==='orders'?orderRows.slice(0,8).map(order=><div className="operator-work-row" key={order.orderId}>
    <div><Typography.Text strong>{'طلب #'+order.orderId}</Typography.Text>
     <div>{'متجر #'+order.storeId+' · '+formatMoney(order.totalMinor,order.currency)}</div>
     <Tag color={order.commissionBps===null?'error':'warning'}>{order.commissionBps===null?'شروط العمولة تحتاج مطابقة':'بانتظار التسوية'}</Tag></div>
    <Button onClick={()=>onNavigate('ledger',order.orderId)}>عرض الدفتر</Button>
   </div>):storeRows.slice(0,8).map(store=><div className="operator-work-row" key={store.id}>
    <div><Typography.Text strong>{store.name}</Typography.Text><div>{store.city+' · #'+store.id}</div>
     <Tag color="warning">بانتظار المراجعة</Tag></div>
    <Button onClick={()=>onNavigate('stores',store.id)}>عرض المتجر</Button>
   </div>)}
   {(filter==='orders'?orderRows.length:storeRows.length)>8?<Button onClick={()=>onNavigate(filter==='orders'?'ledger':'stores')}>عرض القائمة الكاملة</Button>:null}
  </div>;
 const metricCard=(m:typeof metrics[number])=><Card className="operator-metric" key={m.label}>
  <div className="operator-metric-content">
   <div><Typography.Text className="operator-metric-label" strong>{m.label}</Typography.Text>
    <div className="operator-metric-value">{m.value===undefined?<Skeleton.Input active size="small" style={{width:64,minWidth:64}}/>:m.value??'—'}</div></div>
   <span className="operator-metric-icon"><OperatorIcon name={m.icon} size={24}/></span>
  </div>
  <Button className="operator-metric-link" type="link" aria-label={'عرض تفاصيل '+m.label} onClick={()=>onNavigate(m.target,undefined,undefined,undefined,m.view)}>عرض التفاصيل</Button>
 </Card>;
 return <div className="operator-overview">
  <section className="operator-metrics" aria-label="مؤشرات العمليات الرئيسية">
   {metrics.slice(0,4).map(metricCard)}
  </section>
  <div className="operator-overview-grid">
   <Card title="قائمة العمل" className="operator-overview-table" styles={{body:{minWidth:0}}}>
    <div className="operator-overview-toolbar">
     <div className="operator-filter-group">
      <Button type={filter==='orders'?'primary':'default'} onClick={()=>{setFilter('orders');changeQuery('')}}>تسوية الطلبات</Button>
      <Button type={filter==='stores'?'primary':'default'} onClick={()=>{setFilter('stores');changeQuery('')}}>مراجعة المتاجر</Button>
      <Button aria-label="تحديث الرئيسية" icon={<OperatorIcon name="refresh" size={17}/>} loading={reading} onClick={reload}/>
     </div>
     <Input prefix={<OperatorIcon name="search" size={17}/>} value={query} allowClear
      onChange={e=>changeQuery(e.target.value)} placeholder={filter==='orders'?'رقم الطلب أو المتجر':'اسم المتجر أو المدينة'} aria-label="البحث في القائمة"/>
    </div>
    {filter==='orders'&&orders!==null&&!reading?<Space orientation="vertical" style={{width:'100%'}}>
     <Typography.Text type="secondary">مصدر الأرقام دفتر التسويات · آخر قراءة {ordersReadAt?formatProductDateTime(ordersReadAt.toISOString()):'—'}</Typography.Text>
     {missingTerms?<Alert type="warning" title={`طلبات تحتاج مطابقة شروط العمولة: ${missingTerms}`}
      description="تظهر هذه الطلبات أولًا. افتح الدفتر لمراجعة الطلب قبل أي تسوية."/>:null}
    </Space>:null}
    {!reading&&!loading&&!queueFailed&&!q&&orders!==null&&
     !(filter==='orders'?orderRows.length:storeRows.length)?<div className="operator-queue-empty" role="status">
      <span className="operator-queue-empty-icon"><OperatorIcon name={filter==='orders'?'ledger':'stores'} size={24}/></span>
      <Typography.Text strong>{filter==='orders'?'لا توجد طلبات بانتظار التسوية':'لا توجد متاجر بانتظار المراجعة'}</Typography.Text>
      <Typography.Text type="secondary">يمكنك متابعة بقية قوائم العمل أو تحديث القراءة.</Typography.Text>
     </div>:filter==='orders'&&orders===null&&!reading?<Alert type="warning" title="تعذّر تحميل طلبات التسوية." action={<Button onClick={reload}>إعادة المحاولة</Button>}/>:filter==='orders'&&!screens.sm?compactWork:filter==='orders'?<Table rowKey="orderId" columns={orderColumns} dataSource={orderRows} loading={reading} scroll={{x:520}}
      pagination={{pageSize:8,hideOnSinglePage:true}} locale={{emptyText:<Empty description={q?'لا توجد نتائج':'لا توجد طلبات بانتظار التسوية'}/>}}/>:
     queueFailed?<Alert type="warning" title="تعذر تحميل طلبات مراجعة المتاجر." action={<Button onClick={reload}>إعادة المحاولة</Button>}/>:!screens.sm?compactWork:<Table rowKey="id" columns={storeColumns} dataSource={storeRows} loading={loading} scroll={{x:520}}
      pagination={{pageSize:8,hideOnSinglePage:true}} locale={{emptyText:<Empty description={q?'لا توجد نتائج':'لا توجد متاجر بانتظار المراجعة'}/>}}/>}
   </Card>
   <Card title="حالات الدعم المفتوحة" className="operator-overview-side">
    {cases===undefined?<Skeleton active paragraph={{rows:3}} title={false}/>:cases===null?<Typography.Text type="secondary">تعذّر تحميل الحالات.</Typography.Text>:
     cases.items.length?cases.items.slice(0,5).map(c=><div className="operator-overview-case" key={c.id}>
      <Button type="link" style={{padding:0,height:"auto",whiteSpace:"normal",textAlign:"start"}} onClick={()=>onNavigate("support",c.id)}>{c.subject}</Button>
      <Typography.Text type="secondary">حالة #{c.id} · {c.orderId!==null?'طلب #'+c.orderId:'بلاغ منتج'}</Typography.Text>
     </div>):<Typography.Text type="secondary">لا توجد حالات مفتوحة.</Typography.Text>}
    <Button block style={{marginTop:spacing.md}} onClick={()=>onNavigate('support')}>فتح الدعم</Button>
   </Card>
  </div>
  <div className="operator-shortcuts">
   <Card title="متابعة الطلبات والتوصيل">
    <div className="operator-shortcut-list">
     {[
      {label:'طلبات بانتظار قبول المتجر',icon:'catalog',action:()=>onNavigate('order-monitor',undefined,undefined,'pending')},
      {label:'طلبات جاهزة بلا كابتن',icon:'captains',action:()=>onNavigate('dispatch-monitor',undefined,undefined,undefined,'unassigned-deliveries')},
      {label:'عروض توصيل منتهية',icon:'geography',action:()=>onNavigate('dispatch-monitor',undefined,undefined,undefined,'expired-offers')},
     ].map(item=><button key={item.label} type="button" className="operator-shortcut" onClick={item.action}>
      <OperatorIcon name={item.icon} size={18}/><span>{item.label}</span><OperatorIcon name="arrow" size={16}/>
     </button>)}
    </div>
   </Card>
   <Card title="التسويق">
    <div className="operator-shortcut-list">
     <button type="button" className="operator-shortcut" onClick={()=>onNavigate('marketing-overview')}>
      <OperatorIcon name="marketing" size={18}/><span>نظرة عامة على التسويق</span><OperatorIcon name="arrow" size={16}/>
     </button>
     <button type="button" className="operator-shortcut" onClick={()=>onNavigate('delivery-subscriptions')}>
      <OperatorIcon name="ledger" size={18}/><span>اشتراكات التوصيل</span><OperatorIcon name="arrow" size={16}/>
     </button>
    </div>
   </Card>
  </div>
  <OrderAttention client={client} session={session} onNavigate={onNavigate} active={active} refresh={refresh} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
  <ShoppingAttention client={client} session={session} onNavigate={onNavigate} active={active} refresh={refresh}
   onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
  <Typography.Title level={4} style={{margin:0}}>مؤشرات إضافية</Typography.Title>
  {failed?<Alert type="warning" showIcon title="تعذّر تحميل بعض المؤشرات." action={<Button onClick={reload}>إعادة المحاولة</Button>}/>:null}
  <div className="operator-metrics">
   {metrics.slice(4).map(metricCard)}
  </div>
 </div>;
}
