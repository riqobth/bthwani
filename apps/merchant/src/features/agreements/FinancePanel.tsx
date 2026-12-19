import {formatMoney} from '@bthwani/api-client';
import type {WalletBalance,MerchantAgreementVersion} from '@bthwani/api-client';
import {Body,Button,Stack,Title,SectionTitle} from '@bthwani/ui-expo/components';
import {AgreementPanel} from './AgreementPanel';

export function FinancePanel({wallets,walletState,busy,onWallets,versions,onLoad,onConsent}:{
 wallets:WalletBalance[];walletState:'ready'|'unavailable';busy:boolean;onWallets:()=>void;
 versions:MerchantAgreementVersion[]|null;onLoad:()=>void;onConsent:(id:string)=>void;
}){
 return <Stack gap="lg">
  <Stack gap="xs">
   <Title>الاتفاقيات والمالية</Title>
   <Body color="muted">راجع محفظة حساب التاجر وشروط المتجر المحدد.</Body>
  </Stack>
  <Stack background="surface" radius="card" borderWidth={1} borderColor="border" padding="lg" gap="md">
   <Stack flexDirection="row" alignItems="center" gap="sm">
    <Stack flex={1} gap="xs">
     <SectionTitle>محفظة حساب التاجر</SectionTitle>
     <Body color="muted">الأرصدة تخص الحساب عبر جميع متاجره.</Body>
    </Stack>
    <Button compact disabled={busy} onPress={onWallets}>تحديث الرصيد</Button>
   </Stack>
   {walletState==='unavailable'?<Body role="alert" color="warning">تعذر تحميل الأرصدة. أعد التحديث للتحقق.</Body>:
    wallets.length? <Stack flexDirection="row" flexWrap="wrap" gap="md">
     {wallets.map(w=><Stack key={w.accountId} background="control" radius="control" padding="md" gap="xs">
      <Body color="muted">الرصيد · {w.currency}</Body>
      <Body emphasis="strong">{formatMoney(w.balanceMinor,w.currency)}</Body>
      <Body color="muted">بالوحدات النقدية الصغرى</Body>
     </Stack>)}
    </Stack>:<Body color="muted">لا توجد محافظ معروضة لهذا الحساب.</Body>}
  </Stack>
  <AgreementPanel versions={versions} busy={busy} onLoad={onLoad} onConsent={onConsent}/>
 </Stack>;
}
