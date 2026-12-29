import {formatMoney} from '@bthwani/api-client';
import type {ReactNode} from 'react';
import type {WalletBalance,MerchantAgreementVersion} from '@bthwani/api-client';
import {Banner,Body,Button,Card,MetricTile,Row,Stack,Title,SectionTitle} from '@bthwani/ui/components';
import {AgreementPanel} from './AgreementPanel';
import type {AgreementFailure} from './useMerchantFinance';

export function FinancePanel({wallets,walletState,busy,onWallets,versions,failure,onLoad,onConsent,children}:{
 wallets:WalletBalance[];walletState:'ready'|'unavailable';busy:boolean;onWallets:()=>void;
 versions:MerchantAgreementVersion[]|null;failure:AgreementFailure|null;onLoad:()=>void;onConsent:(id:string)=>void;children?:ReactNode;
}){
 return <Stack gap="lg">
  <Stack gap="xs">
   <Title>الاتفاقيات والمالية</Title>
   <Body color="muted">راجع محفظة حساب التاجر وشروط المتجر المحدد.</Body>
  </Stack>
  {children}
  <Card padding="lg" gap="md">
   <Stack flexDirection="row" alignItems="center" gap="sm">
    <Stack flex={1} gap="xs">
     <SectionTitle>محفظة حساب التاجر</SectionTitle>
     <Body color="muted">الأرصدة تخص الحساب عبر جميع متاجره.</Body>
    </Stack>
    <Button compact disabled={busy} onPress={onWallets}>تحديث الرصيد</Button>
   </Stack>
   {walletState==='unavailable'?<Banner tone="warning" role="alert">تعذر تحميل الأرصدة. أعد التحديث للتحقق.</Banner>:
    wallets.length? <Row flexWrap="wrap" gap="md">
     {wallets.map(w=><MetricTile key={w.accountId} label={`الرصيد · ${w.currency}`} value={formatMoney(w.balanceMinor,w.currency)} tone="accent"/>)}
    </Row>:<Body color="muted">لا توجد محافظ معروضة لهذا الحساب.</Body>}
  </Card>
  <AgreementPanel versions={versions} failure={failure} busy={busy} onLoad={onLoad} onConsent={onConsent}/>
 </Stack>;
}
