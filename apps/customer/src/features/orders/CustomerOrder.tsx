import { colors } from '@bthwani/design-tokens';
import { uuid } from 'expo';
import { useState } from 'react';
import { Button, ItemTitle, Field, Body, Stack } from '@bthwani/ui-expo/components';
import type { Order } from '@bthwani/api-client';
import type { Send, Commit } from '@bthwani/ui-expo/delivery-board';

const status={pending:'بانتظار قبول المتجر',accepted:'قيد التجهيز',ready:'جاهز للاستلام',completed:'مكتمل',rejected:'رفض المتجر الطلب',cancelled:'ملغى'};
const progress={expired:'انتهت مهلة العرض دون قبول. لا يزال المبلغ محجوزًا.',offered:'بانتظار كابتن',assigned:'قَبِل الكابتن المهمة',authorized:'بانتظار الاستلام من المتجر',picked_up:'مع الكابتن',delivered:'تم التسليم'};

const payment={not_required:'لا يتطلب دفعًا · الاستلام من المتجر',unpaid:'غير مدفوع',held:'المبلغ محجوز في المحفظة',released:'أُعيد المبلغ إلى المحفظة',settled:'تمت التسوية'};
export function CustomerOrder({order,send,busy,commit}:{order:Order;send:Send;busy:boolean;commit:Commit}){
 const [confirm,setConfirm]=useState<'pay'|'cancel'>();
 const [code,setCode]=useState('');
 const {id,revision,deliveryStatus:stage}=order;
 return <Stack radius={18} padding="4" gap="3" background={colors.surfaceRaised}>
  <ItemTitle align="right">طلب رقم {id}</ItemTitle>
  <Body align="right" color={colors.textAccent} fontWeight="700">{stage?progress[stage]:status[order.status]}</Body>
  {order.items.map(item=><Body align="right" key={item.itemId}>{item.title} × {item.quantity}</Body>)}
  <Body align="right">المتجر رقم {order.storeId} · الإجمالي {`\u2066${order.totalMinor} ${order.currency}\u2069`}</Body>
  {order.paymentStatus?<Body align="right">{payment[order.paymentStatus]}</Body>:null}
  {order.paymentStatus==='unpaid'&&['pending','accepted','ready'].includes(order.status)?
   <Button disabled={busy} onPress={()=>setConfirm('pay')}>الدفع بالمحفظة</Button>:null}
  {order.status==='pending'?<Button disabled={busy} onPress={()=>setConfirm('cancel')}>إلغاء الطلب</Button>:null}
  {confirm?<Stack gap="2">
   <Button disabled={busy} background={colors.actionPrimary} color={colors.textOnAction} onPress={()=>{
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
  </Stack>:null}
  {order.status==='ready'&&!stage&&order.paymentStatus==='held'?<Button disabled={busy} onPress={()=>send(id,{action:'request',revision})}>طلب توصيل بعد الدفع</Button>:null}
  {stage==='expired'?<Button disabled={busy} background={colors.actionPrimary} color={colors.textOnAction} onPress={()=>send(id,{action:'request',revision})}>إعادة طلب التوصيل</Button>:null}
  {stage==='offered'||stage==='expired'?<Button disabled={busy} onPress={()=>send(id,{action:'withdraw',revision})}>العودة للاستلام من المتجر</Button>:null}
  {stage==='picked_up'?<>
   <Body align="right">بعد استلام طلبك، أدخل الرمز المعروض لدى الكابتن لتأكيد التسليم.</Body>
   <Field aria-label="رمز التسليم" placeholder="رمز التسليم" align="center" direction="ltr" autoCapitalize="none"
    autoCorrect={false} maxLength={8} value={code} disabled={busy} onChangeText={v=>setCode(v.toLowerCase())}/>
   <Button disabled={busy||!(/^[a-f0-9]{8}$/.test(code))} background={colors.actionPrimary} color={colors.textOnAction}
    onPress={()=>{send(id,{action:'receive',revision,handoffCode:code});setCode('')}}>تأكيد استلام الطلب</Button>
  </>:null}
 </Stack>;
}
