import {StoreDefaultsEditor} from '../appearance/StoreDefaultsEditor';
import {ApplicationAppearancePanel} from '../appearance/ApplicationAppearancePanel';
import {StoreAppearancePanel} from '../stores/StoreAppearancePanel';
import type {
  Session,
  StoreSubmission,
  productClient,
} from "@bthwani/api-client";
import { Tabs } from "antd";
import { OperationsOverview } from "./OperationsOverview";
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
export const sectionDescriptions: Record<string,string> = {
 appearance:"راجع مظهر المتاجر وانشر الإصدارات المعتمدة.",
 "app-appearance":"أدر هوية التطبيقات وألوانها.",
 overview:"متابعة قوائم المراجعة والوصول إلى أدوات التشغيل.",
  security:"إدارة كلمة المرور والجلسات النشطة لحسابك.",
  "content-reviews":"راجع النصوص المقدمة قبل إتاحتها لزوار المتاجر.",
  support:"تابع حالات الدعم واقرأ تفاصيل الطلب قبل الرد أو التصعيد.",
  stores:"راجع طلبات نشر المتاجر وحدد طريقة ظهورها أو أعدها للتعديل.",
  wallets:"راجع بيانات الشحن وأدلة التمويل قبل تسجيل الرصيد.",
  merchants:"تابع قبول التجار وحالة حساباتهم.",
  captains:"تابع قبول الكباتن وحالة عملهم.",
  ledger:"راجع القيود والأرصدة والطلبات التي تحتاج إلى تسوية.",
  "return-payment-evidence":"راجع أدلة دفع المرتجعات المسجلة.",
  geography:"أدر المدن ومناطق الخدمة المستخدمة في العناوين والتوصيل.",
};
type Props = {
  client: ReturnType<typeof productClient>;
  submissions: StoreSubmission[];
  loadingQueue: boolean;
  activeKey: string;
  search: string;
  supportTarget?: number;
  onNavigate: (key:string,caseId?:number)=>void;
  onReload: () => Promise<void>;
  onUnauthorized: () => void;
  onForbidden: () => void;
};
export function OperatorPanels({
  client,
  submissions,
  loadingQueue,
  activeKey,
  search,
  supportTarget,
  onNavigate,
  onReload,
  onUnauthorized,
  onForbidden,
}: Props) {
  const loadQueue = onReload;
  return (
    <Tabs
        activeKey={activeKey} onChange={onNavigate} tabBarStyle={{display:"none"}}
        items={[
          {key:"overview",label:"مركز العمليات",children:<OperationsOverview search={search} client={client} submissions={submissions} loading={loadingQueue} onNavigate={onNavigate} onReload={loadQueue}/>},
          {key:"store-default",label:"مظهر جميع المتاجر",children:<StoreDefaultsEditor client={client} session={BROWSER_SESSION}/>},
          {key:"app-appearance",label:"مظهر التطبيقات",children:<ApplicationAppearancePanel client={client} session={BROWSER_SESSION}/>},
          {key:"appearance",label:"مظهر المتاجر",children:<StoreAppearancePanel client={client} session={BROWSER_SESSION}/>},
          {key:"security",label:"أمان الحساب",children:<PasswordPanel client={client} session={BROWSER_SESSION}/>},
          {key:"content-reviews",label:"مراجعات المتاجر",children:<StoreReviewModeration client={client} session={BROWSER_SESSION} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"support",label:"دعم الطلبات",children:<SupportPanel initialCaseId={supportTarget} client={client} session={BROWSER_SESSION} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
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
        ].map(item=>({...item,children:
          <div style={{display:"flex",flexDirection:"column",gap:16,minWidth:0}}>
            {item.children}
          </div>
        }))}
      />
  );
}
