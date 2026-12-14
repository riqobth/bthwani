import { Market, type Attempt } from '../discovery/Market';
import { useState } from 'react';
import { H4, Paragraph, YStack } from 'tamagui';
import { type Order, type WalletBalance } from '../../../../../packages/api-client/src';
import { DeliveryBoard } from '../../../../../packages/ui-expo/src/DeliveryBoard';

import { CustomerOrder } from '../orders/CustomerOrder';

type Account={orders:Order[];wallet:WalletBalance[]};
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
