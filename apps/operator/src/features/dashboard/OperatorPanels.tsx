import {AppearanceEditor} from '../appearance/AppearanceEditor';
import {BannersPanel} from '../content/BannersPanel';
import {PlatformAnalyticsPanel} from '../analytics/PlatformAnalyticsPanel';
import {PromotionsPanel} from '../promotions/PromotionsPanel';
import {FleetPanel} from '../fleet/FleetPanel';
import {LogisticsPanel} from '../logistics/LogisticsPanel';
import {MobilityPanel} from '../mobility/MobilityPanel';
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
import { PoliciesPanel } from "../policies/PoliciesPanel";
import { SupportPanel } from "../support/SupportPanel";
import { StoreReviewModeration } from "../stores/StoreReviewModeration";
import { StoreReviewQueue } from "../stores/StoreReviewQueue";

const BROWSER_SESSION: Session = { mode: "browser" };
export const sectionDescriptions: Record<string,string> = {
 appearance:"أدر مظهر التطبيقات وجميع المتاجر أو متجر محدد من مكان واحد.",
 overview:"متابعة قوائم المراجعة والوصول إلى أدوات التشغيل.",
 analytics:"مؤشرات المنصة المباشرة وحركة الطلبات والمبيعات المكتملة من مصادرها المعتمدة.",
 promotions:"متابعة كوبونات المتاجر المفعّلة بتمويل التاجر للقراءة فقط.",
  security:"إدارة كلمة المرور والجلسات النشطة لحسابك.",
  "content-banners":"إدارة لافتات الواجهة المنشورة في الصفحة الرئيسية لتطبيق العميل.",
  "content-reviews":"راجع النصوص المقدمة قبل إتاحتها لزوار المتاجر.",
  support:"تابع حالات الدعم واقرأ تفاصيل الطلب قبل الرد أو التصعيد.",
  stores:"راجع طلبات نشر المتاجر وحدد طريقة ظهورها أو أعدها للتعديل.",
  wallets:"راجع بيانات الشحن وأدلة التمويل قبل تسجيل الرصيد.",
  merchants:"تابع قبول التجار وحالة حساباتهم.",
  captains:"تابع قبول الكباتن وحالة عملهم.",
 fleet:"مراجعة وتوثيق مركبات الكباتن ضمن الأسطول.",
 logistics:"إدارة طلبات توصيل الطرود المستقلة وتسعيرها ومتابعة حالتها.",
 mobility:"متابعة رحلات نقل الركاب المستقلة للقراءة فقط.",
  ledger:"راجع القيود والأرصدة والطلبات التي تحتاج إلى تسوية.",
  "return-payment-evidence":"راجع أدلة دفع المرتجعات المسجلة.",
  geography:"أدر المدن ومناطق الخدمة المستخدمة في العناوين والتوصيل.",
  policies:"استعرض السياسات المفعّلة من مالكيها المعماريين وانتقل إلى أدوات إدارتها.",
};
type Props = {
  client: ReturnType<typeof productClient>;
  submissions: StoreSubmission[];
  loadingQueue: boolean;
  activeKey: string;
  storeTarget?: {id:number};
  storeReviewTarget?: number;
  supportTarget?: number;
  onNavigate: (key:string,targetId?:number)=>void;
  onReload: () => Promise<void>;
  onUnauthorized: () => void;
  onForbidden: () => void;
};
export function OperatorPanels({
  client,
  submissions,
  loadingQueue,
  activeKey,
  storeTarget,
  storeReviewTarget,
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
          {key:"overview",label:"مركز العمليات",children:<OperationsOverview storeTarget={storeTarget} client={client} submissions={submissions} loading={loadingQueue} onNavigate={onNavigate} onReload={loadQueue}/>},
          {key:"analytics",label:"التحليلات",children:<PlatformAnalyticsPanel client={client} session={BROWSER_SESSION} onNavigate={onNavigate} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"appearance",label:"محرر المظهر",children:<AppearanceEditor client={client} session={BROWSER_SESSION} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"promotions",label:"العروض والكوبونات",children:<PromotionsPanel client={client} session={BROWSER_SESSION} onNavigate={onNavigate} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"security",label:"أمان الحساب",children:<PasswordPanel client={client} session={BROWSER_SESSION}/>},
          {key:"content-banners",label:"لافتات الواجهة",children:<BannersPanel client={client} session={BROWSER_SESSION} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"content-reviews",label:"مراجعات المتاجر",children:<StoreReviewModeration client={client} session={BROWSER_SESSION} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"support",label:"دعم الطلبات",children:<SupportPanel initialCaseId={supportTarget} client={client} session={BROWSER_SESSION} onUnauthorized={onUnauthorized} onForbidden={onForbidden} onSupportChanged={loadQueue}/>},
          {
            key: "stores",
            label: "مراجعة المتاجر",
            children: (
              <StoreReviewQueue
                client={client}
                session={BROWSER_SESSION}
                submissions={submissions}
                loading={loadingQueue}
                initialStoreId={storeReviewTarget}
                onClearStoreFilter={() => onNavigate("stores")}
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
            key: "fleet",
            label: "الأسطول والمركبات",
            children: (
              <FleetPanel
                client={client}
                session={BROWSER_SESSION}
                onUnauthorized={onUnauthorized}
                onForbidden={onForbidden}
              />
            ),
          },
          {
            key: "logistics",
            label: "الطرود واللوجستيات",
            children: (
              <LogisticsPanel
                client={client}
                session={BROWSER_SESSION}
                onUnauthorized={onUnauthorized}
                onForbidden={onForbidden}
              />
            ),
          },
          {
            key: "mobility",
            label: "نقل الركاب",
            children: (
              <MobilityPanel
                active={activeKey === "mobility"}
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
          {
            key: "policies",
            label: "السياسات",
            children: (
              <PoliciesPanel
                client={client}
                session={BROWSER_SESSION}
                onNavigate={onNavigate}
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
