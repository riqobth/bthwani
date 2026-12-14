import { useState } from 'react';
import { Button, H4, Input, Paragraph, YStack } from 'tamagui';
import { type Order } from '../../../../packages/api-client/src';
import { DeliveryBoard, type Send } from '../../../../packages/ui-expo/src/DeliveryBoard';

const status={pending:'بانتظار قبول المتجر',accepted:'قيد التجهيز',ready:'جاهز للاستلام',completed:'مكتمل',rejected:'رفض المتجر الطلب',cancelled:'ملغى'};
const progress={offered:'بانتظار كابتن',assigned:'قَبِل الكابتن المهمة',authorized:'بانتظار الاستلام من المتجر',picked_up:'مع الكابتن',delivered:'تم التسليم'};

function CustomerOrder({order,send,busy}:{order:Order;send:Send;busy:boolean}){
 const [code,setCode]=useState('');
 const {id,revision,deliveryStatus:stage}=order;
 return <YStack rounded={18} p="4" gap="3" bg="white">
  <H4 text="right">طلب رقم {id}</H4>
  <Paragraph text="right" color="#12634F" fontWeight="700">{stage?progress[stage]:status[order.status]}</Paragraph>
  {order.items.map(item=><Paragraph text="right" key={item.itemId}>{item.title} × {item.quantity}</Paragraph>)}
  <Paragraph text="right">المتجر رقم {order.storeId} · الإجمالي {`\u2066${order.totalMinor} ${order.currency}\u2069`}</Paragraph>
  {order.status==='ready'&&!stage?<Button disabled={busy} onPress={()=>send(id,{action:'request',revision})}>طلب توصيل بعد الدفع</Button>:null}
  {stage==='offered'?<Button disabled={busy} onPress={()=>send(id,{action:'withdraw',revision})}>العودة للاستلام من المتجر</Button>:null}
  {stage==='picked_up'?<>
   <Paragraph text="right">بعد استلام طلبك، أدخل الرمز المعروض لدى الكابتن لتأكيد التسليم.</Paragraph>
   <Input aria-label="رمز التسليم" placeholder="رمز التسليم" text="center" direction="ltr" autoCapitalize="none"
    autoCorrect={false} maxLength={8} value={code} disabled={busy} onChangeText={v=>setCode(v.toLowerCase())}/>
   <Button disabled={busy||!(/^[a-f0-9]{8}$/.test(code))} bg="#12634F" color="white"
    onPress={()=>{send(id,{action:'receive',revision,handoffCode:code});setCode('')}}>تأكيد استلام الطلب</Button>
  </>:null}
 </YStack>;
}
export default function Customer(){
 return <DeliveryBoard<Order> title="طلباتي" subtitle="تابع طلبك من المتجر حتى الاستلام." empty="لا توجد طلبات بعد."
  load={(client,session)=>client.customerOrders(session)}
  render={(rows,send,busy)=>rows.slice().reverse().map(order=>
   <CustomerOrder key={order.id} order={order} send={send} busy={busy}/>)}/>;
}
