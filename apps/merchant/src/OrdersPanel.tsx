import { Button, H3, Paragraph, YStack } from 'tamagui';
import type { Order, OrderTransitionInput } from './merchant';

type Props = {
 orders: Order[];
 busy: boolean;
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

export function OrdersPanel({ orders, busy, onTransition }: Props) {
 return (
  <YStack gap="3">
   <H3 text="right">طلبات المتجر</H3>
   {orders.length === 0 ? (
    <Paragraph text="right">لا توجد طلبات لهذا المتجر بعد.</Paragraph>
   ) : (
    orders.map(order => (
     <YStack key={order.id} gap="2" p="3" borderWidth={1} borderColor="border-color" rounded="4">
      <Paragraph text="right">
       طلب #{order.id} — {statusLabel[order.status]} ({order.totalMinor} {order.currency})
      </Paragraph>
      {order.items.map(line => (
       <Paragraph key={line.itemId} text="right">
        • {line.title} × {line.quantity} ({line.lineTotalMinor} {order.currency})
       </Paragraph>
      ))}
      <YStack flexDirection="row" gap="2">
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
       {order.status === 'ready' ? (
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
