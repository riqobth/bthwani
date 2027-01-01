import {router} from 'expo-router';
import {formatMoney,type ProductClient,type Session,type Order} from '@bthwani/api-client';
import {Banner,Body,Button,Stack} from '@bthwani/ui/components';
import {useWalletFunds} from '../finance/useWalletFunds';

export function OrderWalletReview({client,session,order,busy,onConfirm,onBack}:{
 client:ProductClient;session:Session;order:Order;busy:boolean;onConfirm:()=>void;onBack:()=>void
}){
 const currency=order.currency;
 const {balance,recheck}=useWalletFunds(client,session,currency);
 const amount=order.paymentSplit?.walletMinor??order.totalMinor;
 const insufficient=typeof balance==='number'&&balance<amount;
 return <Stack gap="sm">
  <Body>المبلغ المطلوب حجزه · {formatMoney(amount,currency)}</Body>
  {balance===undefined?<Body color="muted" role="status">جارٍ التحقق من رصيد المحفظة…</Body>:
   balance===null?<Banner tone="warning" role="status">تعذّر عرض الرصيد الآن. سيُراجع الخادم الرصيد عند تأكيد الدفع.</Banner>:
   <Body color="muted">الرصيد المتاح · {formatMoney(balance,currency)}</Body>}
  {insufficient?<Banner tone="warning" role="status">
   الرصيد غير كافٍ. المبلغ المتبقي · {formatMoney(amount-balance,currency)}
  </Banner>:null}
  {insufficient?<Button variant="secondary" disabled={busy} onPress={()=>{
   onBack();router.push({pathname:'/',params:{account:'1',accountSection:'wallet'}});
  }}>عرض المحفظة</Button>:null}
  {balance===null||insufficient?<Button variant="ghost" disabled={busy} onPress={recheck}>إعادة التحقق من الرصيد</Button>:null}
  <Button variant="primary" disabled={busy||balance===undefined||insufficient} onPress={onConfirm}>
   {`تأكيد حجز ${formatMoney(amount,currency)}`}
  </Button>
  <Button disabled={busy} onPress={onBack}>تراجع</Button>
 </Stack>;
}
