import {useState} from 'react';
import type {Session} from '@bthwani/api-client';
import {Button,Stack} from '@bthwani/ui-expo/components';
import type { ProductClient as Client } from '@bthwani/api-client';
import {WalletReceiptLookup} from './WalletReceiptLookup';
import {WalletChangePanel} from '@bthwani/ui-expo/wallet-change';

export function CustomerWalletTools({client,session,scope}:{client:Client;session:Session;scope:string}){
 const [tool,setTool]=useState<'receipt'|'change'|null>(null);
 if(!tool)return <Stack gap="sm">
  <Button variant="secondary" onPress={()=>setTool('receipt')}>عرض إيصال شحن</Button>
  <Button variant="secondary" onPress={()=>setTool('change')}>تغيير محفظة الدفع</Button>
 </Stack>;
 return <Stack gap="sm">
  <Button variant="ghost" onPress={()=>setTool(null)}>العودة إلى رصيدي</Button>
  {tool==='receipt'?<WalletReceiptLookup client={client} session={session}/>:
   <WalletChangePanel scope={scope} client={client} session={session}/>}
 </Stack>;
}
