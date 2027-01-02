import type {ProductClient,Session} from '@bthwani/api-client';
import {formatMoney} from '@bthwani/api-client';
import {Banner,Body,Button,Stack} from '@bthwani/ui/components';
import {useWalletFunds} from './useWalletFunds';

function displayMoney(minor:number,currency:string){
 return `\u2066${formatMoney(minor,currency)}\u2069`;
}

export function CheckoutWalletNotice({client,session,currency,amount}:{
 client:ProductClient;session:Session;currency:string;amount:number
}){
 const {balance,recheck}=useWalletFunds(client,session,currency);
 return <Stack gap="xs" testID="checkout-wallet-balance">
  {balance===undefined?<Body size="caption" color="muted" role="status">جارٍ التحقق من رصيد المحفظة…</Body>:
   balance===null?<Banner tone="warning" role="status">تعذّر عرض الرصيد الآن. يمكنك إعادة التحقق قبل الدفع.</Banner>:
   <Body size="caption" color="muted">الرصيد المتاح · {displayMoney(balance,currency)}</Body>}
  {typeof balance==='number'&&balance<amount?<Banner tone="warning" role="status">
   تحتاج إلى {displayMoney(amount-balance,currency)} إضافية في المحفظة لإتمام الدفع.
  </Banner>:null}
  {(balance===null||(typeof balance==='number'&&balance<amount))?
   <Stack alignItems="flex-start"><Button compact variant="ghost" onPress={recheck}>إعادة التحقق من الرصيد</Button></Stack>:null}
 </Stack>;
}
