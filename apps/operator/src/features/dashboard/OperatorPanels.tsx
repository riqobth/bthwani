import {
  type Session,
  type StoreSubmission,
  productClient,
} from "@bthwani/api-client";
import { Card, Tabs } from "antd";
import { PasswordPanel } from "../auth/PasswordPanel";
import { CaptainAdmissionPanel } from "../captains/CaptainAdmissionPanel";
import { LedgerOverviewPanel } from "../finance/LedgerOverviewPanel";
import { ReturnPaymentEvidencePanel } from "../finance/ReturnPaymentEvidencePanel";
import { WalletCreditPanel } from "../finance/WalletCreditPanel";
import { ServiceAreaPanel } from "../geography/ServiceAreaPanel";
import { MerchantAdmissionPanel } from "../merchants/MerchantAdmissionPanel";
import { SupportPanel } from "../support/SupportPanel";
import { StoreReviewModeration } from "../stores/StoreReviewModeration";
import { StoreReviewQueue } from "../stores/StoreReviewQueue";

const BROWSER_SESSION: Session = { mode: "browser" };
type Props = {
  client: ReturnType<typeof productClient>;
  submissions: StoreSubmission[];
  loadingQueue: boolean;
  wide: boolean;
  onReload: () => Promise<void>;
  onUnauthorized: () => void;
  onForbidden: () => void;
};
export function OperatorPanels({
  client,
  submissions,
  loadingQueue,
  wide,
  onReload,
  onUnauthorized,
  onForbidden,
}: Props) {
  const loadQueue = onReload;
  return (
    <Card>
      <Tabs
        tabPlacement={wide ? "start" : "top"}
        defaultActiveKey="stores"
        items={[
          {key:"security",label:"أمان الحساب",children:<PasswordPanel client={client} session={BROWSER_SESSION}/>},
          {key:"content-reviews",label:"مراجعات المتاجر",children:<StoreReviewModeration client={client} session={BROWSER_SESSION} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"support",label:"دعم الطلبات",children:<SupportPanel client={client} session={BROWSER_SESSION} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {
            key: "stores",
            label: "مراجعة المتاجر",
            children: (
              <StoreReviewQueue
                client={client}
                session={BROWSER_SESSION}
                submissions={submissions}
                loading={loadingQueue}
                onReload={loadQueue}
                onUnauthorized={onUnauthorized}
                onForbidden={onForbidden}
              />
            ),
          },
          {
            key: "wallets",
            label: "شحن المحافظ",
            children: (
              <WalletCreditPanel
                client={client}
                session={BROWSER_SESSION}
                onUnauthorized={onUnauthorized}
                onForbidden={onForbidden}
              />
            ),
          },
          {
            key: "merchants",
            label: "إدارة التجار",
            children: (
              <MerchantAdmissionPanel
                client={client}
                session={BROWSER_SESSION}
                onUnauthorized={onUnauthorized}
                onForbidden={onForbidden}
              />
            ),
          },
          {
            key: "captains",
            label: "إدارة الكباتن",
            children: (
              <CaptainAdmissionPanel
                client={client}
                session={BROWSER_SESSION}
                onUnauthorized={onUnauthorized}
                onForbidden={onForbidden}
              />
            ),
          },
          {
            key: "ledger",
            label: "دفتر الأستاذ",
            children: (
              <LedgerOverviewPanel
                client={client}
                session={BROWSER_SESSION}
                onUnauthorized={onUnauthorized}
                onForbidden={onForbidden}
              />
            ),
          },
          {
            key: "return-payment-evidence",
            label: "أدلة دفع المرتجعات",
            children: (
              <ReturnPaymentEvidencePanel
                client={client}
                session={BROWSER_SESSION}
                onUnauthorized={onUnauthorized}
                onForbidden={onForbidden}
              />
            ),
          },
          {
            key: "geography",
            label: "المدن ومناطق الخدمة",
            children: (
              <ServiceAreaPanel
                client={client}
                session={BROWSER_SESSION}
                onUnauthorized={onUnauthorized}
                onForbidden={onForbidden}
              />
            ),
          },
        ]}
      />
    </Card>
  );
}
