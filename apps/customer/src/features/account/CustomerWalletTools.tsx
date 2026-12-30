import {useState} from 'react';
import type {Session} from '@bthwani/api-client';
import {Button,Stack} from '@bthwani/ui/components';
import type { ProductClient as Client } from '@bthwani/api-client';
import {WalletReceiptLookup} from './WalletReceiptLookup';
import {WalletChangePanel} from '@bthwani/ui/wallet-change';
import {CustomerGiftCreditsPanel} from './CustomerGiftCreditsPanel';
import {CustomerLoyaltyCard} from './CustomerLoyaltyCard';

export function CustomerWalletTools({client,session,scope}:{client:Client;session:Session;scope:string}){
 const [tool,setTool]=useState<'receipt'|'change'|'gifts'|'loyalty'|null>(null);
 if(!tool)return <Stack gap="sm">
  <Button variant="secondary" onPress={()=>setTool('receipt')}>عرض إيصال شحن</Button>
  <Button variant="secondary" onPress={()=>setTool('change')}>تغيير محفظة الدفع</Button>
  <Button variant="secondary" onPress={()=>setTool('gifts')}>أرصدة الهدايا</Button>
  <Button variant="secondary" onPress={()=>setTool('loyalty')}>نقاط الولاء</Button>
 </Stack>;
 return <Stack gap="sm">
  <Button variant="ghost" onPress={()=>setTool(null)}>العودة إلى رصيدي</Button>
  {tool==='receipt'?<WalletReceiptLookup client={client} session={session}/>:
   tool==='change'?<WalletChangePanel scope={scope} client={client} session={session}/>:
   tool==='gifts'?<CustomerGiftCreditsPanel key={scope} scope={scope} client={client} session={session}/>:
   <CustomerLoyaltyCard client={client} session={session}/>}
 </Stack>;
}
