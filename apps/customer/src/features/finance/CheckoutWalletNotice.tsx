import type {ProductClient,Session} from '@bthwani/api-client';
import {formatMoney} from '@bthwani/api-client';
import {Banner,Body,Button,Stack} from '@bthwani/ui/components';
import {useWalletFunds} from './useWalletFunds';

export function CheckoutWalletNotice({client,session,currency,amount}:{
 client:ProductClient;session:Session;currency:string;amount:number
}){
 const {balance,recheck}=useWalletFunds(client,session,currency);
 return <Stack gap="xs" testID="checkout-wallet-balance">
  {balance===undefined?<Body color="muted" role="status">جارٍ التحقق من رصيد المحفظة…</Body>:
   balance===null?<Banner tone="warning" role="status">تعذّر عرض الرصيد الآن. يمكنك إعادة التحقق قبل الدفع.</Banner>:
   <Body color="muted">الرصيد المتاح · {formatMoney(balance,currency)}</Body>}
  {typeof balance==='number'&&balance<amount?<Banner tone="warning" role="status">
   تحتاج إلى {formatMoney(amount-balance,currency)} إضافية في المحفظة لإتمام الدفع.
  </Banner>:null}
  {(balance===null||(typeof balance==='number'&&balance<amount))?
   <Button compact variant="ghost" onPress={recheck}>إعادة التحقق من الرصيد</Button>:null}
 </Stack>;
}
