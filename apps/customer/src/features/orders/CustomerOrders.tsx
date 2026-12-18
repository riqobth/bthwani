import {useEffect,useState,type Dispatch,type SetStateAction} from 'react';
import type { CustomerOrderFilter, CustomerOrderPage,Session } from '@bthwani/api-client';
import { parseIntegerInput, ServiceError } from '@bthwani/api-client';
import { Body, Button, Field, Row, Stack } from '@bthwani/ui-expo/components';
import type { Client,Commit,Send } from '@bthwani/ui-expo/delivery-board';
import { OrderConversation,OrderNotifications } from '@bthwani/ui-expo/order-conversation';
import {router} from 'expo-router';
import {LiveDeliveryLocation} from './LiveDeliveryLocation';
import { CustomerOrder } from './CustomerOrder';

const filters = [
 ['all', 'كل الطلبات', 'لا توجد طلبات بعد.'],
 ['active', 'قيد التنفيذ', 'لا توجد طلبات قيد التنفيذ.'],
 ['past', 'الطلبات السابقة', 'لا توجد طلبات سابقة.'],
] as const;
export type OrderFilter = CustomerOrderFilter;
type PageRead={key:string;result:CustomerOrderPage|'unavailable'};

export function CustomerOrders({client,session,filter,onFilter,cursors,setCursors,onReceipt,send,busy,commit}:{
 client:Client;session:Session;filter:OrderFilter;onFilter:(next:OrderFilter)=>void;
 cursors:number[];setCursors:Dispatch<SetStateAction<number[]>>;onReceipt:(id:number)=>void;send:Send;busy:boolean;commit:Commit;
}){
 const [lookup,setLookup]=useState('');
 const orderNumber=parseIntegerInput(lookup,1,Number.MAX_SAFE_INTEGER);
 const [retry,setRetry]=useState(0);
 const [read,setRead]=useState<PageRead>();
 const before=cursors.at(-1);
 const key=filter+':'+(before??'newest')+':'+retry;
 const current=read?.key===key?read.result:undefined;

 useEffect(()=>{
  if(busy)return;
  let current=true;
  let timer:ReturnType<typeof setTimeout>|undefined;
  async function fetchPage(){
   try{
    const result=await client.customerOrderPage(session,filter,before);
    if(!current)return;
    setRead({key,result});
    if(filter!=='past'&&before===undefined)timer=setTimeout(()=>void fetchPage(),12000);
   }catch(e){
    if(!current)return;
    setRead({key,result:'unavailable'});
    if(e instanceof ServiceError&&[502,503,504].includes(e.status)&&filter!=='past'&&before===undefined){
     timer=setTimeout(()=>void fetchPage(),12000);
    }
   }
  }
  void fetchPage();
  return ()=>{current=false;if(timer!==undefined)clearTimeout(timer)};
 },[client,session,filter,before,key,busy]);

 const page=current&&current!=='unavailable'?current:undefined;
 const next=page?.more?page.items.at(-1)?.id:undefined;
 return <Stack gap="md" testID="customer-order-history">
  <OrderNotifications client={client} session={session} busy={busy} onOpen={id=>router.replace({pathname:'/',params:{conversation:String(id)}})}/>
  <Stack gap="xs" testID="customer-order-lookup">
   <Field label="رقم الطلب" aria-label="رقم الطلب" align="right" keyboardType="numeric"
    value={lookup} onChangeText={setLookup} disabled={busy}/>
   <Button variant="secondary" disabled={busy||orderNumber===null}
    onPress={()=>{if(orderNumber!==null)onReceipt(orderNumber)}}>البحث عن إيصال الطلب</Button>
  </Stack>
  <Row gap="xs" flexWrap="wrap">
   {filters.map(([id,label])=><Button key={id} selected={id===filter} disabled={busy}
    variant={id===filter?'tonal':'secondary'} onPress={()=>{setCursors([]);onFilter(id)}}>{label}</Button>)}
  </Row>
  {current===undefined?<Body align="right" role="status">جارٍ تحميل الطلبات…</Body>:null}
  {current==='unavailable'?<Stack gap="sm">
   <Body align="right" role="alert" color="warning">تعذرت قراءة الطلبات. لا يمكن عرض هذه الصفحة الآن.</Body>
   <Button disabled={busy} onPress={()=>setRetry(n=>n+1)}>إعادة قراءة الطلبات</Button>
  </Stack>:null}
  {page?.items.length===0?<Body align="right" role="status">{before===undefined?filters.find(([id])=>id===filter)?.[2]:'لا توجد طلبات أقدم في هذه الصفحة.'}</Body>:null}
  {page?.items.map(order=><Stack key={order.id} gap="xs" testID={`customer-history-order-${order.id}`}>
   <CustomerOrder key={`${order.revision}:${order.paymentStatus}`} order={order} send={send} busy={busy} commit={commit}/>
   {order.status==='ready'&&['authorized','picked_up'].includes(order.deliveryStatus??'')?
    <LiveDeliveryLocation client={client} session={session} id={order.id}/>:null}
   <OrderConversation client={client} session={session} orderId={order.id} canSend={['pending','accepted','ready'].includes(order.status)}/>
   <Button variant="ghost" onPress={()=>onReceipt(order.id)}>عرض إيصال الطلب</Button>
  </Stack>)}
  {before!==undefined||next!==undefined?<Row gap="sm" flexWrap="wrap">
   {before!==undefined?<Button disabled={busy} variant="ghost" onPress={()=>setCursors(value=>value.slice(0,-1))}>الصفحة الأحدث</Button>:null}
   {next!==undefined?<Button disabled={busy} onPress={()=>setCursors(value=>value.at(-1)===next?value:[...value,next])}>عرض طلبات أقدم</Button>:null}
  </Row>:null}
 </Stack>;
}
