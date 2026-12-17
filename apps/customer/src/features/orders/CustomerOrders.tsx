import type { Order } from '@bthwani/api-client';
import { Body, Button, Row, Stack } from '@bthwani/ui-expo/components';
import type { Commit, Send } from '@bthwani/ui-expo/delivery-board';
import { CustomerOrder } from './CustomerOrder';

const filters = [
 ['all', 'كل الطلبات', 'لا توجد طلبات بعد.'],
 ['active', 'قيد التنفيذ', 'لا توجد طلبات قيد التنفيذ.'],
 ['past', 'الطلبات السابقة', 'لا توجد طلبات سابقة.'],
] as const;
export type OrderFilter = (typeof filters)[number][0];

function isActive(order: Order) {
 return order.status === 'pending' || order.status === 'accepted' || order.status === 'ready';
}

export function CustomerOrders({orders,filter,onFilter,onReceipt,send,busy,commit}:{
 orders:Order[];filter:OrderFilter;onFilter:(next:OrderFilter)=>void;onReceipt:(id:number)=>void;send:Send;busy:boolean;commit:Commit;
}){
 if(!orders.length)return <Body align="right">لا توجد طلبات بعد.</Body>;
 const visible=(filter==='all'?orders.slice():orders.filter(order=>isActive(order)===(filter==='active'))).reverse();
 return <Stack gap="md" testID="customer-order-history">
  <Row gap="xs" flexWrap="wrap">
   {filters.map(([id,label])=><Button key={id} selected={id===filter}
    variant={id===filter?'tonal':'secondary'} onPress={()=>onFilter(id)}>{label}</Button>)}
  </Row>
  {visible.length===0?<Body align="right" role="status">{filters.find(([id])=>id===filter)?.[2]}</Body>:null}
  {visible.map(order=><Stack key={order.id} gap="xs" testID={`customer-history-order-${order.id}`}>
   <CustomerOrder key={`${order.revision}:${order.paymentStatus}`} order={order} send={send} busy={busy} commit={commit}/>
   <Button variant="ghost" onPress={()=>onReceipt(order.id)}>عرض إيصال الطلب</Button>
  </Stack>)}
 </Stack>;
}
