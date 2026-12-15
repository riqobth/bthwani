import { Button, H3, Paragraph, YStack } from 'tamagui';
import type { Order, OrderTransitionInput } from '@bthwani/api-client';

type Props = {
 orders: Order[];
 busy: boolean;
 onRefresh: () => void;
 onTransition: (orderId: number, input: OrderTransitionInput) => void;
};

const statusLabel: Record<Order['status'], string> = {
 pending: 'بانتظار القبول',
 accepted: 'مقبول',
 ready: 'جاهز للتسليم',
 completed: 'مكتمل',
 cancelled: 'ملغي من العميل',
 rejected: 'مرفوض'
};

const deliveryLabel: Record<NonNullable<Order['deliveryStatus']>, string> = {
 expired: 'انتهت مهلة العرض. بانتظار اختيار العميل للتوصيل أو الاستلام.',
 offered: 'بانتظار قبول كابتن من المتجر',
 assigned: 'قبل الكابتن المهمة. تحقّق من حضوره قبل الإذن بالاستلام.',
 authorized: 'بانتظار تأكيد الكابتن استلام الطلب',
 picked_up: 'الطلب مع الكابتن بانتظار تأكيد العميل',
 delivered: 'أكّد العميل استلام الطلب'
};

export function OrdersPanel({ orders, busy, onRefresh, onTransition }: Props) {
 return (
  <YStack gap="3">
   <H3 text="right">طلبات المتجر</H3>
   <Button disabled={busy} onPress={onRefresh}>تحديث الطلبات والتوصيل</Button>
   {orders.length === 0 ? (
    <Paragraph text="right">لا توجد طلبات لهذا المتجر بعد.</Paragraph>
   ) : (
    orders.map(order => (
     <YStack key={order.id} gap="2" p="3" borderWidth={1} borderColor="border-color" rounded="4">
      <Paragraph text="right">
       طلب #{order.id} — {statusLabel[order.status]} ({order.totalMinor} {order.currency})
      </Paragraph>
      {order.totalMinor===0?<Paragraph text="right">لا يتطلب دفعًا · الاستلام من المتجر</Paragraph>:null}
      {order.deliveryStatus ? (
       <Paragraph text="right">{deliveryLabel[order.deliveryStatus]}</Paragraph>
      ) : null}
      {order.items.map(line => (
       <Paragraph key={line.itemId} text="right">
        • {line.title} × {line.quantity} ({line.lineTotalMinor} {order.currency})
       </Paragraph>
      ))}
      <YStack flexDirection="row" flexWrap="wrap" gap="2">
       {order.status === 'pending' ? (
        <>
         <Button
          theme="accent"
          disabled={busy}
          onPress={() => onTransition(order.id, { action: 'accept', revision: order.revision })}
         >
          قبول الطلب
         </Button>
         <Button
          disabled={busy}
          onPress={() => onTransition(order.id, { action: 'reject', revision: order.revision })}
         >
          رفض الطلب
         </Button>
        </>
       ) : null}
       {order.status === 'accepted' ? (
        <Button
         theme="accent"
         disabled={busy}
         onPress={() => onTransition(order.id, { action: 'mark_ready', revision: order.revision })}
        >
         تجهيز الطلب
        </Button>
       ) : null}
       {order.deliveryStatus === 'assigned' ? (
        <>
         <Button theme="accent" disabled={busy}
          onPress={() => onTransition(order.id, { action: 'authorize', revision: order.revision })}>
          السماح بالاستلام
         </Button>
         <Button disabled={busy}
          onPress={() => onTransition(order.id, { action: 'reoffer', revision: order.revision })}>
          إعادة عرض المهمة
         </Button>
        </>
       ) : null}
       {order.status === 'ready' && !order.deliveryStatus ? (
        <Button
         theme="accent"
         disabled={busy}
         onPress={() => onTransition(order.id, { action: 'complete', revision: order.revision })}
        >
         إكمال الطلب
        </Button>
       ) : null}
      </YStack>
     </YStack>
    ))
   )}
  </YStack>
 );
}
