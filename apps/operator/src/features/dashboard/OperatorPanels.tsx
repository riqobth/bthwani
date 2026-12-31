import type {OperatorSectionView} from '../../ui/operator-destination';
import { Component, lazy, Suspense, type ReactNode } from "react";

import type {
  Session,
  OperatorOrderMonitorFilters,
  StoreSubmission,
  productClient,
} from "@bthwani/api-client";
import { Alert, Button, Space, Spin, Tabs } from "antd";
import { Link } from "react-router";
import { operatorDestination } from "../../ui/operator-destination";
import { OperationsOverview } from "./OperationsOverview";

// Load each workspace when it is first opened. Tabs retain visited panels.
const CataloguePanel = lazy(() => import("../catalog/CataloguePanel").then(module => ({ default: module.CataloguePanel })));
const AppearanceEditor = lazy(() => import("../appearance/AppearanceEditor").then(module => ({ default: module.AppearanceEditor })));
const BannersPanel = lazy(() => import("../content/BannersPanel").then(module => ({ default: module.BannersPanel })));
const PlatformAnalyticsPanel = lazy(() => import("../analytics/PlatformAnalyticsPanel").then(module => ({ default: module.PlatformAnalyticsPanel })));
const MarketingPanel = lazy(() => import("../promotions/MarketingPanel").then(module => ({ default: module.MarketingPanel })));
const ReelsPanel = lazy(() => import("../content/ReelsPanel").then(module => ({ default: module.ReelsPanel })));
const MarketingOverview = lazy(() => import("../promotions/MarketingOverview").then(module => ({ default: module.MarketingOverview })));
const OrderMonitor = lazy(() => import("../orders/OrderMonitor").then(module => ({default:module.OrderMonitor})));
const OrderCancellationPolicyPanel = lazy(() => import("../orders/OrderCancellationPolicyPanel").then(module => ({default:module.OrderCancellationPolicyPanel})));
const OrderAttentionPolicyPanel = lazy(() => import("../orders/OrderAttentionPolicyPanel").then(module => ({default:module.OrderAttentionPolicyPanel})));
const PromotionsPanel = lazy(() => import("../promotions/PromotionsPanel").then(module => ({ default: module.PromotionsPanel })));
const FleetPanel = lazy(() => import("../fleet/FleetPanel").then(module => ({ default: module.FleetPanel })));
const LogisticsPanel = lazy(() => import("../logistics/LogisticsPanel").then(module => ({ default: module.LogisticsPanel })));
const DeveloperAdminPanel = lazy(() => import("../developer/DeveloperAdminPanel").then(module => ({ default: module.DeveloperAdminPanel })));
const SystemObservabilityPanel = lazy(() => import("../observability/SystemObservabilityPanel").then(module => ({default:module.SystemObservabilityPanel})));
const FeatureFeasibilityPanel = lazy(() => import("../feasibility/FeatureFeasibilityPanel").then(module => ({ default: module.FeatureFeasibilityPanel })));
const DeliverySubscriptionStudy = lazy(() => import("../promotions/delivery/DeliverySubscriptionStudy").then(module => ({ default: module.DeliverySubscriptionStudy })));
const GlobalShoppingPanel = lazy(() => import("../shopping/GlobalShoppingPanel").then(module => ({ default: module.GlobalShoppingPanel })));
const MobilityPanel = lazy(() => import("../mobility/MobilityPanel").then(module => ({ default: module.MobilityPanel })));
const PasswordPanel = lazy(() => import("../auth/PasswordPanel").then(module => ({ default: module.PasswordPanel })));
const CaptainAdmissionPanel = lazy(() => import("../captains/CaptainAdmissionPanel").then(module => ({ default: module.CaptainAdmissionPanel })));
const LedgerOverviewPanel = lazy(() => import("../finance/LedgerOverviewPanel").then(module => ({ default: module.LedgerOverviewPanel })));
const AccountingPeriodsPanel = lazy(() => import("../finance/AccountingPeriodsPanel").then(module => ({ default: module.AccountingPeriodsPanel })));
const CaptainAppealsPanel = lazy(() => import("../support/CaptainAppealsPanel").then(module => ({ default: module.CaptainAppealsPanel })));
const ReturnPaymentEvidencePanel = lazy(() => import("../finance/ReturnPaymentEvidencePanel").then(module => ({ default: module.ReturnPaymentEvidencePanel })));
const WalletCreditPanel = lazy(() => import("../finance/WalletCreditPanel").then(module => ({ default: module.WalletCreditPanel })));
const CaptainPayoutReviewPanel = lazy(() => import("../finance/PayoutReviewPanel").then(module => ({ default: module.CaptainPayoutReviewPanel })));
const CaptainPayPanel = lazy(() => import("../finance/CaptainPayPanel").then(module => ({ default: module.CaptainPayPanel })));
const PayoutReviewPanel = lazy(() => import("../finance/PayoutReviewPanel").then(module => ({ default: module.PayoutReviewPanel })));
const WalletChangeReviewPanel = lazy(() => import("../finance/WalletChangeReviewPanel").then(module => ({ default: module.WalletChangeReviewPanel })));
const ServiceAreaPanel = lazy(() => import("../geography/ServiceAreaPanel").then(module => ({ default: module.ServiceAreaPanel })));
const StoreStaffPolicyPanel = lazy(() => import('../merchants/StoreStaffPolicyPanel').then(module => ({default:module.StoreStaffPolicyPanel})));
const DeliveryThresholdPolicyPanel = lazy(() => import('../merchants/DeliveryThresholdPolicyPanel').then(module => ({default:module.DeliveryThresholdPolicyPanel})));
const MerchantAdmissionPanel = lazy(() => import("../merchants/MerchantAdmissionPanel").then(module => ({ default: module.MerchantAdmissionPanel })));
const PolicyCenterPanel = lazy(() => import("../policy-center/PolicyCenterPanel").then(module => ({ default: module.PolicyCenterPanel })));
const ParcelPolicyPanel = lazy(() => import("../logistics/ParcelPolicyPanel").then(module => ({ default: module.ParcelPolicyPanel })));
const CommissionPolicyPanel = lazy(() => import("../finance/CommissionPolicyPanel").then(module => ({ default: module.CommissionPolicyPanel })));
const SyntheticDeliveryFundingPanel = lazy(() => import("../finance/SyntheticDeliveryFundingPanel").then(module => ({ default: module.SyntheticDeliveryFundingPanel })));
const DeliveryFundingPanel = lazy(() => import("../finance/DeliveryFundingPanel").then(module => ({ default: module.DeliveryFundingPanel })));
const SupportPanel = lazy(() => import("../support/SupportPanel").then(module => ({ default: module.SupportPanel })));
const StoreReviewModeration = lazy(() => import("../stores/StoreReviewModeration").then(module => ({ default: module.StoreReviewModeration })));
const DiscoveryCategoriesPanel = lazy(() => import("../stores/DiscoveryCategoriesPanel").then(module => ({ default: module.DiscoveryCategoriesPanel })));
const PublishedStoreDirectory = lazy(() => import("../stores/PublishedStoreDirectory").then(module => ({ default: module.PublishedStoreDirectory })));
const StoreReviewQueue = lazy(() => import("../stores/StoreReviewQueue").then(module => ({ default: module.StoreReviewQueue })));
const ClassifiedsModerationPanel = lazy(() => import("../classifieds/ClassifiedsModerationPanel").then(module => ({ default: module.ClassifiedsModerationPanel })));
const CompanyEmployeesPanel = lazy(() => import("../employees/CompanyEmployeesPanel").then(module => ({ default: module.CompanyEmployeesPanel })));
const CompanyAccountingPanel = lazy(() => import("../company-finance/CompanyAccountingPanel").then(module => ({ default: module.CompanyAccountingPanel })));

// A failed workspace download can occur after deployment or a connection
// interruption. Keep navigation available and offer an explicit reload.
class WorkspaceBoundary extends Component<{ children: ReactNode }, { failed: boolean }> {
  state = { failed: false };
  static getDerivedStateFromError() {
    return { failed: true };
  }
  render() {
    if (this.state.failed) return (
      <Alert type="warning" showIcon title="تعذر فتح مساحة العمل"
        description={<Space orientation="vertical">
          <span>تحقق من الاتصال. قد تؤدي إعادة تحميل الصفحة إلى فقدان التعديلات غير المحفوظة.</span>
          <Button onClick={() => window.location.reload()}>إعادة تحميل الصفحة</Button>
        </Space>} />
    );
    return this.props.children;
  }
}

export const sectionDescriptions: Record<string,string> = {
 "delivery-subscriptions":"ادرس تغطية اشتراك التوصيل وشروطه وتكلفته قبل اعتماد أي خطة.",
 "feature-feasibility":"جرّب نماذج الجوائز والإعلانات والذكاء ببيانات محلية.",
 "order-monitor":"ابحث في طلبات المتاجر وتابع حالتها وبياناتها التشغيلية.",
 "dispatch-monitor":"تابع مراحل التوصيل والكباتن المسندة إليهم الطلبات.",
 'marketing-overview':"تابع الحملات الجارية والمجدولة ونتائج استخدام العروض.",
 appearance:"أدر مظهر التطبيقات وجميع المتاجر أو متجر محدد من مكان واحد.",
 overview:"متابعة قوائم المراجعة والوصول إلى أدوات التشغيل.",
 analytics:"مؤشرات المنصة المباشرة وحركة الطلبات والمبيعات المكتملة من مصادرها المعتمدة.",
 catalog:"إدارة هويات المنتجات ومتغيراتها ونطاق إتاحتها للمتاجر.",
 "discovery-categories":"إدارة تصنيفات الصفحة الرئيسية ووجهاتها وربط المتاجر بها.",
 "marketing-campaigns":"إدارة ظهور الحملات التي سمح بها التجار في المنصة.",
 "marketing-results":"متابعة نتائج الطلبات المرتبطة بكوبونات الحملات.",
 promotions:"متابعة كوبونات المتاجر المفعّلة بتمويل التاجر للقراءة فقط.",
  security:"إدارة كلمة المرور والجلسات النشطة لحسابك.",
  "content-banners":"إدارة لافتات الواجهة المنشورة في الصفحة الرئيسية لتطبيق العميل.",
  "content-reels":"إنشاء ومراجعة ونشر فيديوهات ريلز الاكتشاف المرتبطة بالمتاجر والمنتجات والعروض.",
  "content-reviews":"راجع النصوص المقدمة قبل إتاحتها لزوار المتاجر.",
  support:"تابع حالات الدعم واقرأ تفاصيل الطلب قبل الرد أو التصعيد.",
  stores:"راجع طلبات نشر المتاجر وحدد طريقة ظهورها أو أعدها للتعديل.",
  wallets:"راجع بيانات الشحن وأدلة التمويل قبل تسجيل الرصيد.",
  "captain-payouts":"راجع طلبات سحب أرباح الكباتن وطابق نتائج التحويل.",
 "captain-pay":"اعتمد سياسة أجر الكابتن التجريبية وراجع قيود الأرباح.",
 "payouts":"راجع طلبات سحب مستحقات التجار وطابق نتائج التحويل.",
  "wallet-changes":"راجع طلبات تغيير محافظ العملاء بعد التحقق من الملكية.",
  "merchant-wallet-changes":"راجع طلبات تغيير محافظ التجار بعد التحقق من الملكية.",
  "captain-wallet-changes":"راجع طلبات تغيير محافظ الكباتن بعد التحقق من الملكية.",
  merchants:"تابع قبول التجار وحالة حساباتهم.",
  captains:"تابع قبول الكباتن وحالة عملهم.",
 fleet:"مراجعة وتوثيق مركبات الكباتن ضمن الأسطول.",
 logistics:"إدارة طلبات وصل لي وتسعيرها ومتابعة حالتها.",
 mobility:"متابعة رحلات نقل الركاب المستقلة للقراءة فقط.",
  ledger:"راجع القيود والأرصدة والطلبات التي تحتاج إلى تسوية.",
  "return-payment-evidence":"راجع أدلة دفع المرتجعات المسجلة.",
  geography:"أدر المدن ومناطق الخدمة المستخدمة في العناوين والتوصيل.",
  policies:"راجع القواعد السارية ونطاقها وانتقل إلى القسم المسؤول عن إدارتها.",
  developer:"إدارة مفاتيح API المحددة ونقاط Webhook الموقّعة وسجل التسليم المحجوب.",
 "system-observability":"راقب زمن استجابة API وضغط قاعدة البيانات والمهام الخلفية ضمن فترة محددة.",
  "global-shopping":"إدارة طلبات الشراء من المواقع العالمية بشكل منفصل عن «وصل لي».",
  classifieds:"مراجعة إعلانات السوق المفتوح الشخصية والبلاغات دون عرض أرقام التواصل.",
  "company-employees":"إدارة سجل موظفي شركة بثواني والمناوبات والمستندات بمعزل عن حسابات الدخول والصلاحيات.",
  "company-accounting":"دفتر المالية الداخلية للشركة (فواتير الموردين والمصروفات والأجور والسلف) بمعزل عن دفاتر التجار الخاصة.",
};
type Props = {
  client: ReturnType<typeof productClient>;
  session: Session;
  submissions: StoreSubmission[];
  loadingQueue: boolean;
  queueFailed: boolean;
  activeKey: string;
  sectionView?: string | null;
  sectionNavigationKey: string;
  storeTarget?: {id:number};
  storeReviewTarget?: number;
  storeReviewNavigationKey: string;
  ledgerOrderId?: number;
  ledgerStoreId?: number;
  ledgerShoppingEvidenceId?: number;
  captainTarget?: number;
  supportTarget?: number;
  onNavigate: (key:string,targetId?:number,storeId?:number,orderStatus?:OperatorOrderMonitorFilters['status'],view?:OperatorSectionView)=>void;
  onReload: () => Promise<void>;
  onUnauthorized: () => void;
  onForbidden: () => void;
};
export function OperatorPanels({
  client,
  session,
  submissions,
  loadingQueue,
  queueFailed,
  activeKey,
  sectionView,
  sectionNavigationKey,
  storeTarget,
  storeReviewTarget,
  storeReviewNavigationKey,
  ledgerOrderId,
  ledgerStoreId,
  ledgerShoppingEvidenceId,
  captainTarget,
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
          {key:"overview",label:"الرئيسية",children:<OperationsOverview active={activeKey==="overview"} onUnauthorized={onUnauthorized} onForbidden={onForbidden} storeTarget={storeTarget} client={client} session={session} submissions={submissions} loading={loadingQueue} queueFailed={queueFailed} onNavigate={onNavigate} onReload={loadQueue}/>},
          {key:"analytics",label:"التحليلات",children:<PlatformAnalyticsPanel client={client} session={session} onNavigate={onNavigate} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"appearance",label:"محرر المظهر",children:<AppearanceEditor client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"catalog",label:"كتالوج المنتجات",children:<CataloguePanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"discovery-categories",label:"تصنيفات الصفحة الرئيسية",children:<DiscoveryCategoriesPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"marketing-campaigns",label:"حملات المنصة",children:<MarketingPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"marketing-overview",label:"نظرة عامة على التسويق",children:<MarketingOverview client={client} session={session} onNavigate={onNavigate} onUnauthorized={onUnauthorized}/>},
          {key:"delivery-subscriptions",label:"اشتراكات التوصيل",children:<DeliverySubscriptionStudy client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"order-monitor",label:"متابعة الطلبات",children:activeKey==="order-monitor"&&(sectionView==="order-conditions"||sectionView==="cancellation-conditions")?
            <Space orientation="vertical" size="middle" style={{width:"100%"}}>
              <Link to={operatorDestination("order-monitor")}>العودة إلى متابعة الطلبات</Link>
              {sectionView==="cancellation-conditions"?
                <OrderCancellationPolicyPanel client={client} session={session} active={true} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>:
                <OrderAttentionPolicyPanel client={client} session={session} active={true} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>}
            </Space>:
            <Space orientation="vertical" size="middle" style={{width:"100%"}}>
              <Link to={operatorDestination("order-monitor",undefined,undefined,undefined,"order-conditions")}>مدد متابعة طلبات المتاجر</Link>
              <Link to={operatorDestination("order-monitor",undefined,undefined,undefined,"cancellation-conditions")}>سياسة إلغاء طلبات المتاجر</Link>
              <OrderMonitor mode="orders" active={activeKey==="order-monitor"} client={client} session={session} onNavigate={onNavigate} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
            </Space>},
          {key:"dispatch-monitor",label:"متابعة التوصيل",children:<OrderMonitor mode="dispatch" active={activeKey==="dispatch-monitor"} client={client} session={session} onNavigate={onNavigate} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"marketing-results",label:"نتائج التسويق",children:<MarketingPanel resultsOnly client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"promotions",label:"العروض والكوبونات",children:<PromotionsPanel client={client} session={session} onNavigate={onNavigate} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"security",label:"أمان الحساب",children:<PasswordPanel client={client} session={session}/>},
          {key:"content-banners",label:"لافتات الواجهة",children:<BannersPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"content-reels",label:"ريلز الاكتشاف",children:<ReelsPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"content-reviews",label:"تقييمات المتاجر",children:<StoreReviewModeration client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"support",label:"دعم الطلبات",children:activeKey==="support"&&sectionView==="captain-appeals"?
            <Space orientation="vertical" size="middle" style={{width:"100%"}}>
              <Link to={operatorDestination("support")}>العودة إلى الدعم</Link>
              <CaptainAppealsPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
            </Space>:
            <SupportPanel openViewKey={sectionView==="open"&&activeKey==="support"?sectionNavigationKey:undefined} initialCaseId={supportTarget} client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden} onSupportChanged={loadQueue} onOpenOrder={id=>onNavigate('order-monitor',id)}/>},
          {
            key: "stores",
            label: "اعتماد المتاجر",
            children: (
              <Space orientation="vertical" size="middle" style={{width:"100%"}}>
                <Space wrap>
                  <Button type={sectionView==="published"||sectionView==="delivery-threshold-policy"||sectionView==="staff-policy"?"default":"primary"} onClick={()=>onNavigate("stores")}>طلبات النشر</Button>
                  <Button type={sectionView==="published"?"primary":"default"} onClick={()=>onNavigate("stores",undefined,undefined,undefined,"published")}>المتاجر المنشورة</Button>
                </Space>
                <Button type={sectionView==="delivery-threshold-policy"?"primary":"default"} onClick={()=>onNavigate("stores",undefined,undefined,undefined,"delivery-threshold-policy")}>سياسة حدود التوصيل</Button>
                <Button type={sectionView==="staff-policy"?"primary":"default"} onClick={()=>onNavigate("stores",undefined,undefined,undefined,"staff-policy")}>سياسة دعوات الموظفين</Button>
                {sectionView==="staff-policy"?
                  <StoreStaffPolicyPanel client={client} session={session} active={activeKey==="stores"} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>:
                 sectionView==="delivery-threshold-policy"?
                  <DeliveryThresholdPolicyPanel client={client} session={session} active={activeKey==="stores"} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>:
                 sectionView==="published"?
                  <PublishedStoreDirectory client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>:
                  <StoreReviewQueue
                    key={storeReviewTarget===undefined?'all-stores':storeReviewNavigationKey}
                    client={client}
                    session={session}
                    submissions={submissions}
                    loading={loadingQueue}
                    failed={queueFailed}
                    initialStoreId={storeReviewTarget}
                    onClearStoreFilter={() => onNavigate("stores")}
                    onReload={loadQueue}
                    onUnauthorized={onUnauthorized}
                    onForbidden={onForbidden}
                  />}
              </Space>
            ),
          },
          {
            key: "wallets",
            label: "مطابقة شحن المحافظ",
            children: (
              <WalletCreditPanel
                client={client}
                session={session}
                onUnauthorized={onUnauthorized}
                onForbidden={onForbidden}
              />
            ),
          },
          {key:"captain-payouts",label:"سحب أرباح الكباتن",children:<CaptainPayoutReviewPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {key:"captain-pay",label:"أجور الكباتن",children:<CaptainPayPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>},
          {
            key: "payouts",
            label: "سحب المستحقات",
            children: <PayoutReviewPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden} />,
          },
          {
            key: "wallet-changes",
            label: "مراجعة تغيير المحافظ",
            children: <WalletChangeReviewPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden} />,
          },
          {
            key: "merchant-wallet-changes",
            label: "مراجعة تغيير محافظ التجار",
            children: <WalletChangeReviewPanel walletOwner="merchant" client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden} />,
          },
          {
            key: "captain-wallet-changes",
            label: "مراجعة تغيير محافظ الكباتن",
            children: <WalletChangeReviewPanel walletOwner="captain" client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden} />,
          },
          {
            key: "merchants",
            label: "حسابات التجار",
            children: (
              <MerchantAdmissionPanel
                client={client}
                session={session}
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
                session={session}
                personId={captainTarget}
                activeOnly={sectionView==="active"}
                initialView={sectionView==="joining"?"joining":"accounts"}
                onViewChange={(view)=>onNavigate("captains",undefined,undefined,undefined,view==="joining"?"joining":undefined)}
                onShowAll={()=>onNavigate("captains")}
                onClearTarget={()=>onNavigate('captains')}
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
                session={session}
                onUnauthorized={onUnauthorized}
                onForbidden={onForbidden}
              />
            ),
          },
          {
            key: "logistics",
            label: "وصل لي",
            children: activeKey === "logistics" && sectionView === "service-conditions" ? (
              <Space orientation="vertical" size="middle" style={{width:"100%"}}>
                <Link to={operatorDestination("logistics")}>العودة إلى وصل لي</Link>
                <ParcelPolicyPanel client={client} session={session}
                  onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
              </Space>
            ) : (
              <Space orientation="vertical" size="middle" style={{width:"100%"}}>
                <Link to={operatorDestination("logistics", undefined, undefined, undefined, "service-conditions")}>
                  شروط خدمة وصل لي
                </Link>
                <LogisticsPanel client={client} session={session}
                  onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
              </Space>
            ),
          },
          {
            key: "mobility",
            label: "نقل الركاب",
            children: (
              <MobilityPanel
                active={activeKey === "mobility"}
                client={client}
                session={session}
                onUnauthorized={onUnauthorized}
                onForbidden={onForbidden}
              />
            ),
          },
          {
            key: "ledger",
            label: "دفتر الأستاذ",
            children: activeKey === "ledger" && sectionView === "synthetic-delivery-funding" ? (
              <Space orientation="vertical" size="middle" style={{width:"100%"}}>
                <Link to={operatorDestination("ledger", undefined, ledgerStoreId)}>العودة إلى دفتر الأستاذ</Link>
                <SyntheticDeliveryFundingPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
              </Space>
            ) : activeKey === "ledger" && sectionView === "delivery-funding" ? (
              <Space orientation="vertical" size="middle" style={{width:"100%"}}>
                <Link to={operatorDestination("ledger", undefined, ledgerStoreId)}>العودة إلى دفتر الأستاذ</Link>
                <DeliveryFundingPanel active client={client} session={session}
                  onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
              </Space>
            ) : activeKey === "ledger" && sectionView === "accounting-periods" ? (
              <Space orientation="vertical" size="middle" style={{width:"100%"}}>
                <Link to={operatorDestination("ledger")}>العودة إلى دفتر الأستاذ</Link>
                <AccountingPeriodsPanel client={client} session={session}
                  onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
              </Space>
            ) : activeKey === "ledger" && sectionView === "commissions" ? (
              <Space orientation="vertical" size="middle" style={{width:"100%"}}>
                <Link to={operatorDestination("ledger", undefined, ledgerStoreId)}>العودة إلى دفتر الأستاذ</Link>
                <CommissionPolicyPanel active refresh={0} client={client} session={session}
                  onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>
              </Space>
            ) : (
              <LedgerOverviewPanel
                client={client}
                session={session}
                active={activeKey==="ledger"}
                focusUnsettled={sectionView==="unsettled"&&activeKey==="ledger"?sectionNavigationKey:undefined}
                focusShopping={sectionView==="shopping-evidence"&&activeKey==="ledger"?sectionNavigationKey:undefined}
                shoppingEvidenceId={ledgerShoppingEvidenceId}
                orderId={ledgerOrderId}
                storeId={ledgerStoreId}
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
                session={session}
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
                session={session}
                onUnauthorized={onUnauthorized}
                onForbidden={onForbidden}
              />
            ),
          },
          {
            key: "policies",
            label: "مركز السياسات",
            children: (
              <PolicyCenterPanel
                active={activeKey === "policies"}
                client={client}
                session={session}
                onUnauthorized={onUnauthorized}
                onForbidden={onForbidden}
              />
            ),
          },
          {
            key: "developer",
            label: "إدارة المطورين",
            children: (
              <DeveloperAdminPanel
                client={client}
                session={session}
                onUnauthorized={onUnauthorized}
                onForbidden={onForbidden}
              />
            ),
          },
          {
            key: "system-observability",
            label: "مراقبة النظام",
            children: <SystemObservabilityPanel active={activeKey==="system-observability"} client={client} session={session}
              onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>,
          },
          {
            key: "feature-feasibility",
            label: "دراسات الجدوى",
            children: <FeatureFeasibilityPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>,
          },
          {
            key: "global-shopping",
            label: "الشراء من المواقع العالمية",
            children: <GlobalShoppingPanel client={client} session={session} active={activeKey==="global-shopping"}
              onUnauthorized={onUnauthorized} onForbidden={onForbidden}/> ,
          },
          {
            key: "classifieds",
            label: "السوق المفتوح",
            children: <ClassifiedsModerationPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>,
          },
          {
            key: "company-employees",
            label: "الموظفون",
            children: <CompanyEmployeesPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>,
          },
          {
            key: "company-accounting",
            label: "المالية الداخلية",
            children: <CompanyAccountingPanel client={client} session={session} onUnauthorized={onUnauthorized} onForbidden={onForbidden}/>,
          },
        ].map(item=>({...item,children:
          <div style={{display:"flex",flexDirection:"column",gap:16,minWidth:0}}>
            <WorkspaceBoundary>
              <Suspense fallback={<div role="status" aria-label="جارٍ تحميل مساحة العمل"><Spin size="large" /></div>}>
                {item.children}
              </Suspense>
            </WorkspaceBoundary>
          </div>
        }))}
      />
  );
}
