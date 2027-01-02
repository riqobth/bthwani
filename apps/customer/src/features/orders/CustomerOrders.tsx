import {useCallback,useEffect,useState,type Dispatch,type SetStateAction} from 'react';
import type { BasketReminderItem,CustomerOrderFilter, CustomerOrderPage,Session } from '@bthwani/api-client';
import { parseIntegerInput, ServiceError, validCustomerOrderSearch } from '@bthwani/api-client';
import Feather from '@expo/vector-icons/Feather';
import { Banner, Body, Button, Card, EmptyState, Field, PageTitle, Row, SkeletonCard, Stack } from '@bthwani/ui/components';
import { useDesignTheme } from '@bthwani/ui/theme';
import type { Client,Send } from '@bthwani/ui/delivery-board';
import {InquiryNotifications} from '@bthwani/ui/store-inquiry';
import { OrderNotifications } from '@bthwani/ui/order-conversation';
import {router} from 'expo-router';
import {CustomerOrderTabs} from './CustomerOrderTabs';
import {ReorderButton} from './ReorderReview';
import type {CartDraftBook} from '../cart/useCartDraftBook';
import { CustomerOrder } from './CustomerOrder';
import {ItemRemovalNotice,type ItemRemovalOutcome} from './ItemRemovalNotice';
import {CustomerCaptainTip} from '../finance/CustomerCaptainTip';
import {useOrderActions} from './useOrderActions';
import {OrderActionRecovery} from './OrderActionRecovery';
import {BasketReminderHistory} from '../notifications/BasketReminderHistory';
import {BasketReminderManage} from '../checkout/BasketReminderReview';

const filters = [
 ['all', 'كل الطلبات', 'لا توجد طلبات بعد.'],
 ['active', 'قيد التنفيذ', 'لا توجد طلبات قيد التنفيذ.'],
 ['past', 'الطلبات السابقة', 'لا توجد طلبات سابقة.'],
] as const;
export type OrderFilter = CustomerOrderFilter;
type PageRead={key:string;client:Client;session:Session;result:CustomerOrderPage|'unavailable'};

export function CustomerOrders({client,session,filter,onFilter,cursors,setCursors,onReceipt,send,busy,book,scope,onReminderOpen}:{
 client:Client;session:Session;filter:OrderFilter;onFilter:(next:OrderFilter)=>void;
 cursors:number[];setCursors:Dispatch<SetStateAction<number[]>>;onReceipt:(id:number)=>void;send:Send;busy:boolean;book:CartDraftBook;scope:string;
 onReminderOpen:(items:BasketReminderItem[],id:number)=>void;
}){
 const actions=useOrderActions(client,session,scope);
 const [lookup,setLookup]=useState('');
 const [query,setQuery]=useState('');
 const [search,setSearch]=useState('');
 const [handover,setHandover]=useState<'delivery'|'pickup'>();
 const [storeFilter,setStoreFilter]=useState<number>();
 const draft=query.trim();
 const invalid=!!draft&&!validCustomerOrderSearch(draft);
 const orderNumber=parseIntegerInput(lookup,1,Number.MAX_SAFE_INTEGER);
 const [retry,setRetry]=useState(0);
 const refreshOrder=useCallback(()=>setRetry(n=>n+1),[]);
 const [itemRemovalNotice,setItemRemovalNotice]=useState<ItemRemovalOutcome>();
 const refreshItemRemoval=useCallback((outcome:ItemRemovalOutcome)=>{
  setItemRemovalNotice(outcome);setRetry(n=>n+1);
 },[]);
 const [rescheduleDecision,setRescheduleDecision]=useState<{id:number;accepted:boolean}>();
 const recordRescheduleDecision=useCallback((id:number,accepted:boolean)=>setRescheduleDecision({id,accepted}),[]);
 const [read,setRead]=useState<PageRead>();
 const before=cursors.at(-1);
 const key=`${filter}:${handover??'all'}:${before??'newest'}:${search}:${retry}:${actions.version}`;
 const current=!invalid&&draft===search&&read?.key===key&&read.client===client&&read.session===session?read.result:undefined;

 useEffect(()=>{
  if(invalid||draft===search)return;
  const timer=setTimeout(()=>{setSearch(draft);setCursors([]);setRetry(n=>n+1)},300);
  return ()=>clearTimeout(timer);
 },[draft,invalid,search,setCursors]);

 useEffect(()=>{
  if(busy||actions.busy||invalid||draft!==search)return;
  let current=true;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function fetchPage(){
   try{
    const result=await client.customerOrderPage(session,filter,before,search||undefined,handover);
    if(!current)return;
    setRead({key,client,session,result});
    if(filter!=='past')timer=setTimeout(()=>void fetchPage(),12000);
   }catch(e){
    if(!current)return;
    setRead({key,client,session,result:'unavailable'});
    if((e instanceof TypeError||e instanceof ServiceError&&[502,503,504].includes(e.status))&&filter!=='past'){
     timer=setTimeout(()=>void fetchPage(),12000);
    }
   }
  }
  void fetchPage();
  return ()=>{current=false;if(timer!==undefined)clearTimeout(timer)};
 },[client,session,filter,handover,before,key,busy,actions.busy,invalid,draft,search]);

 const theme=useDesignTheme();
 const savedCartCount=book.drafts.owner===scope
  ?Object.values(book.drafts.stores).filter(cart=>Object.keys(cart).length>0).length
  :0;
 const page=current&&current!=='unavailable'?current:undefined;
 const pageStores=page?Array.from(new Map(page.items.map(o=>[o.storeId,`المتجر #${o.storeId}`])).entries()):[];
 const visibleItems=page?(storeFilter===undefined?page.items:page.items.filter(o=>o.storeId===storeFilter)):[];
 const next=page?.more?page.items.at(-1)?.id:undefined;
 return <Stack gap="md" testID="customer-order-history">
  <PageTitle>طلباتي</PageTitle>
  {itemRemovalNotice?<ItemRemovalNotice outcome={itemRemovalNotice}/>:null}
  <CustomerOrderTabs active="orders" savedCount={savedCartCount} disabled={busy}/>
  <OrderActionRecovery client={client} session={session} actions={actions} busy={busy||actions.busy} onReceipt={onReceipt}/>
  <InquiryNotifications client={client} session={session} busy={busy} onOpen={storeId=>router.replace({pathname:'/store/[id]',params:{id:String(storeId),inquiry:'1',from:'inquiry-history'}})}/>
  <OrderNotifications client={client} session={session} busy={busy} onAttentionOpen={onReceipt}
   onOpen={id=>router.replace({pathname:'/',params:{conversation:String(id)}})}/>
  <BasketReminderManage client={client} session={session} scope={scope} busy={busy}/>
  <BasketReminderHistory client={client} session={session} busy={busy} onOpen={onReminderOpen}/>
  <Row gap="xs" flexWrap="wrap">
   {filters.map(([id,label])=><Button key={id} compact selected={id===filter} disabled={busy}
    variant={id===filter?'tonal':'secondary'} onPress={()=>{setCursors([]);onFilter(id)}}>{label}</Button>)}
  </Row>
  <Row gap="xs" flexWrap="wrap" testID="customer-order-handover-filter">
   {([['all','كل طرق التسليم'],['delivery','التوصيل'],['pickup','الاستلام من المتجر']] as const).map(([id,label])=>{
    const selected=id==='all'?handover===undefined:handover===id;
    return <Button key={id} compact selected={selected} disabled={busy}
     variant={selected?'tonal':'secondary'} onPress={()=>{setCursors([]);setStoreFilter(undefined);setHandover(id==='all'?undefined:id)}}>{label}</Button>;
   })}
  </Row>
  {pageStores.length>1?<Row gap="xs" flexWrap="wrap" testID="customer-order-store-filter">
   <Button compact selected={storeFilter===undefined} disabled={busy}
    variant={storeFilter===undefined?'tonal':'secondary'} onPress={()=>setStoreFilter(undefined)}>كل المتاجر</Button>
   {pageStores.map(([id,label])=><Button key={id} compact selected={storeFilter===id} disabled={busy}
    variant={storeFilter===id?'tonal':'secondary'} onPress={()=>setStoreFilter(id)}>{label}</Button>)}
  </Row>:null}
  <Stack gap="xs">
   <Field label="البحث في طلبات الحالة" value={query} maxLength={80} onChangeText={setQuery}/>
   {query?<Button compact variant="ghost" onPress={()=>setQuery('')}>مسح بحث الطلبات</Button>:null}
   {invalid?<Body role="alert" color="warning">استخدم حتى ٨ كلمات للبحث.</Body>:null}
  </Stack>
  {current===undefined&&!invalid?<Stack gap="sm">
   <Body role="status" color="muted">جارٍ تحميل الطلبات…</Body>
   <SkeletonCard lines={3}/>
  </Stack>:null}
  {current==='unavailable'?<Banner tone="warning">
   <Body role="alert" color="warning">تعذرت قراءة الطلبات. لا يمكن عرض هذه الصفحة الآن.</Body>
   <Button disabled={busy} onPress={()=>setRetry(n=>n+1)}>إعادة قراءة الطلبات</Button>
  </Banner>:null}
  {page?.items.length===0?<EmptyState icon={<Feather name="clipboard" size={24} color={theme.accent}/>} role="status"
   title={search?'لا توجد طلبات مطابقة للبحث.':before===undefined?(filters.find(([id])=>id===filter)?.[2]??'لا توجد طلبات بعد.'):'لا توجد طلبات أقدم في هذه الصفحة.'}/>:null}
  {visibleItems.map(order=><Card key={order.id} padding="md" gap="sm" testID={`customer-history-order-${order.id}`}>
  {rescheduleDecision?.id===order.id?<Banner tone="info" role="status">
   <Body>{rescheduleDecision.accepted?'تم قبول الموعد البديل وتحديث الطلب.':'تم رفض الموعد البديل.'}</Body>
   <Button variant="ghost" onPress={()=>setRescheduleDecision(undefined)}>إغلاق الإشعار</Button>
  </Banner>:null}
   <CustomerOrder key={`${order.revision}:${order.paymentStatus}`} client={client} session={session} order={order} send={send} busy={busy||actions.busy}
    actionPending={!actions.ready||actions.commands.some(a=>a.orderId===order.id)} onAction={actions.start} onChanged={refreshItemRemoval} onRefresh={refreshOrder} onRescheduleDecision={recordRescheduleDecision}/>
   {scope&&order.status==='completed'&&order.deliveryStatus==='delivered'?
    <CustomerCaptainTip key={`${scope}:delivery:${order.id}`} client={client} session={session} scope={scope} kind="delivery" id={order.id}/>:null}
   <Row gap="xs" flexWrap="wrap">
    <Button flex={1} compact variant="primary" onPress={()=>onReceipt(order.id)}>عرض إيصال الطلب</Button>
    <ReorderButton order={order} client={client} scope={scope} book={book} busy={busy||actions.busy}/>
   </Row>
   </Card>)}
  {before!==undefined||next!==undefined?<Row gap="sm" flexWrap="wrap">
   {before!==undefined?<Button disabled={busy} variant="ghost" onPress={()=>setCursors(value=>value.slice(0,-1))}>الصفحة الأحدث</Button>:null}
   {next!==undefined?<Button disabled={busy} onPress={()=>setCursors(value=>value.at(-1)===next?value:[...value,next])}>عرض طلبات أقدم</Button>:null}
  </Row>:null}
  <Card padding="md" gap="xs" testID="customer-order-lookup">
   <Field label="رقم الطلب" aria-label="رقم الطلب" keyboardType="numeric"
    returnKeyType="search" onSubmitEditing={()=>{if(!busy&&orderNumber!==null)onReceipt(orderNumber)}}
    value={lookup} onChangeText={setLookup} disabled={busy}/>
   <Button variant="secondary" disabled={busy||orderNumber===null}
    onPress={()=>{if(orderNumber!==null)onReceipt(orderNumber)}}>البحث عن إيصال الطلب</Button>
  </Card>
 </Stack>;
}
