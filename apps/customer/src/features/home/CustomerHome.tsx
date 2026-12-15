import { Market } from '../discovery/Market';
import { H4, Paragraph, YStack } from 'tamagui';
import { type Order, type WalletBalance, type ReviewedCheckout } from '@bthwani/api-client';
import { DeliveryBoard } from '@bthwani/ui-expo/delivery-board';

import { CustomerOrder } from '../orders/CustomerOrder';

type Account={orders:Order[];wallet:WalletBalance[];attempt:ReviewedCheckout|null};
export default function Customer(){
 return <DeliveryBoard<Account> role="customer" title="المتاجر" subtitle="اختر منتجاتك وتابع طلبك حتى الاستلام." empty="لا توجد طلبات بعد."
  market={(api,scope,busy,commit,rows)=><Market pending={scope?rows?.[0]?.attempt??null:null} api={api} scope={scope} busy={busy} commit={commit}/>}
  load={async(client,session)=>{
   const [orders,wallet,attempt]=await Promise.all([client.customerOrders(session),client.wallet(session),client.activeCheckoutAttempt(session)]);
   return [{orders,wallet,attempt}];
  }}
  render={(rows,send,busy,commit)=>rows.map(({orders,wallet})=><YStack key="account" gap="3">
   <H4 text="right">طلباتي</H4>
   {wallet.map(w=><Paragraph key={w.accountId} text="right">الرصيد المتاح {w.balanceMinor} {w.currency}</Paragraph>)}
   {!orders.length?<Paragraph text="right">لا توجد طلبات بعد.</Paragraph>:null}
   {orders.slice().reverse().map(order=>
    <CustomerOrder key={order.id+':'+order.revision+':'+order.paymentStatus} order={order} send={send} busy={busy} commit={commit}/>)}
  </YStack>)}/>;
}
