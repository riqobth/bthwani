import { uuid } from 'expo';
import { Market, type Attempt } from '../Market';
import { useState } from 'react';
import { Button, H4, Input, Paragraph, YStack } from 'tamagui';
import { type Order, type WalletBalance } from '../../../../packages/api-client/src';
import { DeliveryBoard, type Send, type Commit } from '../../../../packages/ui-expo/src/DeliveryBoard';

const status={pending:'بانتظار قبول المتجر',accepted:'قيد التجهيز',ready:'جاهز للاستلام',completed:'مكتمل',rejected:'رفض المتجر الطلب',cancelled:'ملغى'};
const progress={expired:'انتهت مهلة العرض دون قبول. لا يزال المبلغ محجوزًا.',offered:'بانتظار كابتن',assigned:'قَبِل الكابتن المهمة',authorized:'بانتظار الاستلام من المتجر',picked_up:'مع الكابتن',delivered:'تم التسليم'};

const payment={unpaid:'غير مدفوع',held:'المبلغ محجوز في المحفظة',released:'أُعيد المبلغ إلى المحفظة',settled:'تمت التسوية'};
type Account={orders:Order[];wallet:WalletBalance[]};
function CustomerOrder({order,send,busy,commit}:{order:Order;send:Send;busy:boolean;commit:Commit}){
 const [confirm,setConfirm]=useState<'pay'|'cancel'>();
 const [code,setCode]=useState('');
 const {id,revision,deliveryStatus:stage}=order;
 return <YStack rounded={18} p="4" gap="3" bg="white">
  <H4 text="right">طلب رقم {id}</H4>
  <Paragraph text="right" color="#12634F" fontWeight="700">{stage?progress[stage]:status[order.status]}</Paragraph>
  {order.items.map(item=><Paragraph text="right" key={item.itemId}>{item.title} × {item.quantity}</Paragraph>)}
  <Paragraph text="right">المتجر رقم {order.storeId} · الإجمالي {`\u2066${order.totalMinor} ${order.currency}\u2069`}</Paragraph>
  {order.paymentStatus?<Paragraph text="right">{payment[order.paymentStatus]}</Paragraph>:null}
  {order.paymentStatus==='unpaid'&&['pending','accepted','ready'].includes(order.status)?
   <Button disabled={busy} onPress={()=>setConfirm('pay')}>الدفع بالمحفظة</Button>:null}
  {order.status==='pending'?<Button disabled={busy} onPress={()=>setConfirm('cancel')}>إلغاء الطلب</Button>:null}
  {confirm?<YStack gap="2">
   <Button disabled={busy} bg="#12634F" color="white" onPress={()=>{
    setConfirm(undefined);
    if(confirm==='pay')commit(async(api,s)=>{
     await api.pay(s,order,uuid.v4());
     return 'راجع حالة الدفع المحدّثة للطلب رقم '+id;
    },'تعذّر حجز المبلغ. تحقّق من الرصيد وحالة الطلب.');
    else commit(async(api,s)=>{
     await api.cancel(s,order);
     return 'تم إلغاء الطلب رقم '+id;
    },'تغيّرت حالة الطلب. راجع التفاصيل.');
   }}>{confirm==='pay'?'تأكيد حجز '+order.totalMinor+' '+order.currency:'تأكيد الإلغاء'}</Button>
   <Button disabled={busy} onPress={()=>setConfirm(undefined)}>تراجع</Button>
  </YStack>:null}
  {order.status==='ready'&&!stage&&order.paymentStatus==='held'?<Button disabled={busy} onPress={()=>send(id,{action:'request',revision})}>طلب توصيل بعد الدفع</Button>:null}
  {stage==='expired'?<Button disabled={busy} bg="#12634F" color="white" onPress={()=>send(id,{action:'request',revision})}>إعادة طلب التوصيل</Button>:null}
  {stage==='offered'||stage==='expired'?<Button disabled={busy} onPress={()=>send(id,{action:'withdraw',revision})}>العودة للاستلام من المتجر</Button>:null}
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
 const [pending,setPending]=useState<Attempt>();
 return <DeliveryBoard<Account> role="customer" title="المتاجر" subtitle="اختر منتجاتك وتابع طلبك حتى الاستلام." empty="لا توجد طلبات بعد."
  market={(api,scope,busy,commit)=><Market pending={pending} setPending={setPending} api={api} scope={scope} busy={busy} commit={commit}/>}
  load={async(client,session)=>{
   const [orders,wallet]=await Promise.all([client.customerOrders(session),client.wallet(session)]);
   return [{orders,wallet}];
  }}
  render={(rows,send,busy,commit)=>rows.map(({orders,wallet})=><YStack key="account" gap="3">
   <H4 text="right">طلباتي</H4>
   {wallet.map(w=><Paragraph key={w.accountId} text="right">الرصيد المتاح {w.balanceMinor} {w.currency}</Paragraph>)}
   {!orders.length?<Paragraph text="right">لا توجد طلبات بعد.</Paragraph>:null}
   {orders.slice().reverse().map(order=>
    <CustomerOrder key={order.id+':'+order.revision+':'+order.paymentStatus} order={order} send={send} busy={busy} commit={commit}/>)}
  </YStack>)}/>;
}
