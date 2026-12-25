import {useEffect,useState,type Dispatch,type SetStateAction} from 'react';
import {View} from 'react-native';
import type { CustomerOrderFilter, CustomerOrderPage,Session } from '@bthwani/api-client';
import { parseIntegerInput, ServiceError } from '@bthwani/api-client';
import Feather from '@expo/vector-icons/Feather';
import { Banner, Body, Button, Card, EmptyState, Field, Row, SkeletonCard, Stack } from '@bthwani/ui-expo/components';
import { useDesignTheme } from '@bthwani/ui-expo/theme';
import type { Client,Send } from '@bthwani/ui-expo/delivery-board';
import { OrderConversation,OrderNotifications } from '@bthwani/ui-expo/order-conversation';
import {router} from 'expo-router';
import {LiveDeliveryLocation} from './LiveDeliveryLocation';
import {ReorderButton} from './ReorderReview';
import type {CartDraftBook} from '../cart/useCartDraftBook';
import { CustomerOrder } from './CustomerOrder';
import {searchOrderPage} from './order-page-search';
import {useOrderActions} from './useOrderActions';
import {OrderActionRecovery} from './OrderActionRecovery';

const filters = [
 ['all', 'كل الطلبات', 'لا توجد طلبات بعد.'],
 ['active', 'قيد التنفيذ', 'لا توجد طلبات قيد التنفيذ.'],
 ['past', 'الطلبات السابقة', 'لا توجد طلبات سابقة.'],
] as const;
export type OrderFilter = CustomerOrderFilter;
type PageRead={key:string;result:CustomerOrderPage|'unavailable'};

export function CustomerOrders({client,session,filter,onFilter,cursors,setCursors,onReceipt,send,busy,book,scope}:{
 client:Client;session:Session;filter:OrderFilter;onFilter:(next:OrderFilter)=>void;
 cursors:number[];setCursors:Dispatch<SetStateAction<number[]>>;onReceipt:(id:number)=>void;send:Send;busy:boolean;book:CartDraftBook;scope:string;
}){
 const actions=useOrderActions(client,session,scope);
 const [lookup,setLookup]=useState('');
 const [query,setQuery]=useState('');
 const orderNumber=parseIntegerInput(lookup,1,Number.MAX_SAFE_INTEGER);
 const [retry,setRetry]=useState(0);
 const [read,setRead]=useState<PageRead>();
 const before=cursors.at(-1);
 const key=`${filter}:${before??'newest'}:${retry}:${actions.version}`;
 const current=read?.key===key?read.result:undefined;

 useEffect(()=>{
  if(busy||actions.busy)return;
  let current=true;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function fetchPage(){
   try{
    const result=await client.customerOrderPage(session,filter,before);
    if(!current)return;
    setRead({key,result});
    if(filter!=='past')timer=setTimeout(()=>void fetchPage(),12000);
   }catch(e){
    if(!current)return;
    setRead({key,result:'unavailable'});
    if((e instanceof TypeError||e instanceof ServiceError&&[502,503,504].includes(e.status))&&filter!=='past'){
     timer=setTimeout(()=>void fetchPage(),12000);
    }
   }
  }
  void fetchPage();
  return ()=>{current=false;if(timer!==undefined)clearTimeout(timer)};
 },[client,session,filter,before,key,busy,actions.busy]);

 const theme=useDesignTheme();
 const page=current&&current!=='unavailable'?current:undefined;
 const visible=page?searchOrderPage(page.items,query):[];
 const visibleIds=new Set(visible.map(order=>order.id));
 const next=page?.more?page.items.at(-1)?.id:undefined;
 return <Stack gap="md" testID="customer-order-history">
  <OrderActionRecovery actions={actions} busy={busy||actions.busy} onReceipt={onReceipt}/>
  <OrderNotifications client={client} session={session} busy={busy} onOpen={id=>router.replace({pathname:'/',params:{conversation:String(id)}})}/>
  <Card padding="md" gap="xs" testID="customer-order-lookup">
   <Field label="رقم الطلب" aria-label="رقم الطلب" keyboardType="numeric"
    returnKeyType="search" onSubmitEditing={()=>{if(!busy&&orderNumber!==null)onReceipt(orderNumber)}}
    value={lookup} onChangeText={setLookup} disabled={busy}/>
   <Button variant="secondary" disabled={busy||orderNumber===null}
    onPress={()=>{if(orderNumber!==null)onReceipt(orderNumber)}}>البحث عن إيصال الطلب</Button>
  </Card>
  <Row gap="xs" flexWrap="wrap">
   {filters.map(([id,label])=><Button key={id} selected={id===filter} disabled={busy}
    variant={id===filter?'tonal':'secondary'} onPress={()=>{setCursors([]);onFilter(id)}}>{label}</Button>)}
  </Row>
  {current===undefined?<Stack gap="sm">
   <Body role="status" color="muted">جارٍ تحميل الطلبات…</Body>
   <SkeletonCard lines={3}/>
  </Stack>:null}
  {current==='unavailable'?<Banner tone="warning">
   <Body role="alert" color="warning">تعذرت قراءة الطلبات. لا يمكن عرض هذه الصفحة الآن.</Body>
   <Button disabled={busy} onPress={()=>setRetry(n=>n+1)}>إعادة قراءة الطلبات</Button>
  </Banner>:null}
  {page?.items.length===0?<EmptyState icon={<Feather name="clipboard" size={24} color={theme.accent}/>} role="status"
   title={before===undefined?(filters.find(([id])=>id===filter)?.[2]??'لا توجد طلبات بعد.'):'لا توجد طلبات أقدم في هذه الصفحة.'}/>:null}
  {page?.items.length?<Stack gap="xs">
   <Field label="البحث في طلبات الصفحة" value={query} onChangeText={setQuery}/>
   {query?<Button compact variant="ghost" onPress={()=>setQuery('')}>مسح بحث الطلبات</Button>:null}
   {query&&!visible.length?<Body role="status">لا توجد طلبات مطابقة في هذه الصفحة.</Body>:null}
  </Stack>:null}
  {page?.items.map(order=><View key={order.id} style={{display:visibleIds.has(order.id)?'flex':'none'}}
   accessibilityElementsHidden={!visibleIds.has(order.id)} importantForAccessibility={visibleIds.has(order.id)?'auto':'no-hide-descendants'}>
   <Card padding="md" gap="xs" testID={`customer-history-order-${order.id}`}>
   <CustomerOrder key={`${order.revision}:${order.paymentStatus}`} order={order} send={send} busy={busy||actions.busy}
    actionPending={!actions.ready||actions.commands.some(a=>a.orderId===order.id)} onAction={actions.start}/>
   {visibleIds.has(order.id)&&order.status==='ready'&&['authorized','picked_up'].includes(order.deliveryStatus??'')?
    <LiveDeliveryLocation client={client} session={session} id={order.id}/>:null}
   <OrderConversation client={client} session={session} orderId={order.id} canSend={!actions.busy&&['pending','accepted','ready'].includes(order.status)}/>
   <ReorderButton order={order} client={client} scope={scope} book={book} busy={busy||actions.busy}/>
   <Button variant="ghost" onPress={()=>onReceipt(order.id)}>عرض إيصال الطلب</Button>
   </Card>
  </View>)}
  {before!==undefined||next!==undefined?<Row gap="sm" flexWrap="wrap">
   {before!==undefined?<Button disabled={busy} variant="ghost" onPress={()=>setCursors(value=>value.slice(0,-1))}>الصفحة الأحدث</Button>:null}
   {next!==undefined?<Button disabled={busy} onPress={()=>setCursors(value=>value.at(-1)===next?value:[...value,next])}>عرض طلبات أقدم</Button>:null}
  </Row>:null}
 </Stack>;
}
