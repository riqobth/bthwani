import type {
 ActiveServiceArea,
 CatalogItem,
 DraftProfile,
 MerchantAgreementVersion,
 productClient,
 Session,
 Store,
 StoreBranch,
 StoreBranchInput,
 StoreCaptain,
 WalletBalance,
} from '@bthwani/api-client';
import { Banner, Body, Button, Row, Stack } from '@bthwani/ui/components';
import { useState, type ReactNode } from 'react';
import { View } from 'react-native';
import { FinancePanel } from '../agreements/FinancePanel';
import type { AgreementFailure } from '../agreements/useMerchantFinance';
import { StoreAgreementReadiness } from '../agreements/StoreAgreementReadiness';
import { StorePublicationStatus } from '../stores/publication/StorePublicationStatus';
import { StoreSearchReadiness } from '../stores/publication/StoreSearchReadiness';
import { StoreSubscriptionBillingPanel } from '../agreements/StoreSubscriptionBillingPanel';
import { StorePickupCommissionPanel } from '../agreements/StorePickupCommissionPanel';
import { StoreDeliveryFundingPanel } from '../agreements/StoreDeliveryFundingPanel';
import { CaptainsPanel } from '../captains/CaptainsPanel';
import type { CatalogStockRequest } from '../catalog/catalog-list';
import { CatalogPanel } from '../catalog/CatalogPanel';
import type { useMerchantCatalog } from '../catalog/useMerchantCatalog';
import type { StockInspection } from '../inventory/contracts';
import { StoreSupportPanel } from './StoreSupportPanel';
import { OrdersPanel } from '../orders/OrdersPanel';
import type { useMerchantOrders } from '../orders/useMerchantOrders';
import { MarketingWorkspace } from '../promotions/MarketingWorkspace';
import { StoreStaffPanel } from '../staff/StoreStaffPanel';
import { StoreEmployeesPanel } from '../employees/StoreEmployeesPanel';
import { MerchantPrivateBookPanel } from '../accounting/MerchantPrivateBookPanel';
import { AvailabilityRecovery } from '../stores/availability/AvailabilityRecovery';
import type { BranchSave } from '../stores/locations/BranchesPanel';
import { StoreSettingsPanel } from '../stores/settings/StoreSettingsPanel';
import type { useStoreAvailability } from '../stores/availability/useStoreAvailability';
import { MerchantOverview } from './MerchantOverview';
import {StoreReviewsPanel} from '../stores/reviews/StoreReviewsPanel';
import {StoreInquiryInbox} from './StoreInquiryInbox';
import { MerchantReservationsPanel } from '../reservations/MerchantReservationsPanel';
import type { StoreSettingsSection } from './StoreSettingsNavigation';
import type { useStoreOrderSummary } from './useStoreOrderSummary';
import type { WorkspaceSection } from './WorkspaceNavigation';

function SectionContent({active, children}: {active: boolean; children: ReactNode}) {
 return (
  <View
   style={{display: active ? 'flex' : 'none'}}
   accessibilityElementsHidden={!active}
   importantForAccessibility={active ? 'auto' : 'no-hide-descendants'}
  >
   {children}
  </View>
 );
}

type AvailabilityApi = ReturnType<typeof useStoreAvailability>;
type CatalogApi = ReturnType<typeof useMerchantCatalog>;
type OrdersApi = ReturnType<typeof useMerchantOrders>;
type OrderSummaryApi = ReturnType<typeof useStoreOrderSummary>;

type Props = {
 client: ReturnType<typeof productClient>;
 session: Session;
 selected: Store;
 section: WorkspaceSection;
 reservationEligible: boolean;
 reservationEligibilityLoading: boolean;
 shoppingEnabled: boolean;
 pendingReservationCount?: number;
 inquiryRequest?:{id:number;revision:number};
 settingsSection: StoreSettingsSection;
 onChangeSettingsSection: (section: StoreSettingsSection) => void;
 onSetSection: (section: WorkspaceSection) => void;
 wide: boolean;
 busy: boolean;
 logoutPending: boolean;
 workspaceIncomplete: boolean;
 onReloadWorkspace: () => void;
 profile: DraftProfile | null;
 onProfileChange: (next: DraftProfile) => void;
 onSaveProfile: (input: DraftProfile) => Promise<boolean>;
 activeServiceAreas: ActiveServiceArea[] | null;
 onReloadAreas: () => void;
 availabilityOps: Pick<AvailabilityApi, 'availability' | 'availabilityVerified' | 'pendingAvailability' | 'saveAvailability' | 'recoverAvailability' | 'reloadAvailability'>;
 onReadBranches: () => Promise<StoreBranch[] | null>;
 onSaveBranch: (branchId: string, input: StoreBranchInput) => Promise<BranchSave>;
 items: CatalogItem[] | null;
 catalogStockRequest: {scope: string; storeId: number; itemId: CatalogStockRequest} | null;
 onStockRequestHandled: () => void;
 stockDetail: StockInspection | null;
 onCloseStock: () => void;
 catalog: CatalogApi;
 orderSummary: OrderSummaryApi;
 orderOps: Pick<OrdersApi, 'orders' | 'orderFilter' | 'orderLookup' | 'conversationLookup' | 'orderCutoffs' | 'moreOrders' | 'refreshOrders' | 'acknowledgeReview' | 'recordReturn' | 'transitionStoreOrder' | 'dispatchCaptain'>;
 onOpenCatalog: (itemId: CatalogStockRequest | null) => Promise<boolean>;
 onClearCatalogAccess: () => void;
 onRefreshOrderStock: () => void;
 onRefreshIntake: (section: StoreSettingsSection) => Promise<boolean>;
 rawSectionIsOverview: () => boolean;
 wallets: WalletBalance[];
 walletState: 'ready' | 'unavailable';
 onRefreshWallets: () => void;
 agreements: {storeId: number; versions: MerchantAgreementVersion[]} | null;
 agreementFailure: {storeId: number; reason: AgreementFailure} | null;
 onLoadAgreements: () => void;
 onConsentAgreement: (versionId: string) => void;
 onClearAgreementAccess: () => void;
 captains: StoreCaptain[] | null;
 onSetStoreCaptain: (personId: number, active: boolean) => Promise<boolean>;
};

export function MerchantWorkspaceSections({
 client,
 session,
 selected,
 section,
 reservationEligible,
 reservationEligibilityLoading,
 shoppingEnabled,
 pendingReservationCount = 0,
 inquiryRequest,
 settingsSection,
 onChangeSettingsSection,
 onSetSection,
 wide,
 busy,
 logoutPending,
 workspaceIncomplete,
 onReloadWorkspace,
 profile,
 onProfileChange,
 onSaveProfile,
 activeServiceAreas,
 onReloadAreas,
 availabilityOps,
 onReadBranches,
 onSaveBranch,
 items,
 catalogStockRequest,
 onStockRequestHandled,
 stockDetail,
 onCloseStock,
 catalog,
 orderSummary,
 orderOps,
 onOpenCatalog,
 onClearCatalogAccess,
 onRefreshOrderStock,
 onRefreshIntake,
 rawSectionIsOverview,
 wallets,
 walletState,
 onRefreshWallets,
 agreements,
 agreementFailure,
 onLoadAgreements,
 onConsentAgreement,
 onClearAgreementAccess,
 captains,
 onSetStoreCaptain,
}: Props) {
 const scope = client.context(session);
 const [showPublication, setShowPublication] = useState(false);
 const [showOrderSupport, setShowOrderSupport] = useState(false);
 const [showFinanceExtras, setShowFinanceExtras] = useState(false);
 const [staffTab, setStaffTab] = useState<'permissions' | 'employees'>('permissions');
 const {availability, availabilityVerified, pendingAvailability} = availabilityOps;
 const {orders} = orderOps;
 async function openOverviewSettings(next:StoreSettingsSection) {
  const refreshed=await onRefreshIntake(next);
  if(refreshed&&rawSectionIsOverview()){
   onChangeSettingsSection(next);
   onSetSection('store');
   return true;
  }
  return false;
 }
 return (
  <>
   {section === 'overview' && reservationEligibilityLoading ? (
    <Body role="status" color="muted">جارٍ التحقق من أهلية الحجوزات لهذا المتجر…</Body>
   ) : null}
   {workspaceIncomplete ? (
    <Banner tone="warning">
     <Stack gap="sm">
      <Body>تعذّر تحديث بعض بيانات هذا المتجر.</Body>
      <Button disabled={busy} onPress={onReloadWorkspace}>إعادة تحميل بيانات المتجر</Button>
     </Stack>
    </Banner>
   ) : null}
   {section === 'overview' && !shoppingEnabled && reservationEligible ? (
    <Stack gap="md">
     <Body emphasis="strong">العروض والحجوزات</Body>
     {pendingReservationCount > 0 ? <Body color="muted">{pendingReservationCount === 1 ? 'لديك طلب حجز جديد بانتظار المراجعة.' : `لديك ${pendingReservationCount} طلبات حجز جديدة بانتظار المراجعة.`}</Body> : null}
     <Button onPress={()=>onSetSection('reservations')}>فتح العروض والحجوزات</Button>
    </Stack>
   ) : null}
   {section === 'overview' && shoppingEnabled ? (
    <MerchantOverview
     client={client}
     session={session}
     storeId={selected.id}
     wide={wide}
     orders={orders}
     summary={orderSummary.summary}
     attentionRevision={orderSummary.revision}
     onRefreshSummary={orderSummary.refresh}
     onOpenCatalog={onOpenCatalog}
     onCatalogDenied={onClearCatalogAccess}
     onSettings={openOverviewSettings}
     busy={busy}
     onOrders={() => {
      onSetSection('orders');
      void orderOps.refreshOrders('all', [], false, null);
     }}
     onActiveOrders={() => {
      onSetSection('orders');
      void orderOps.refreshOrders('active', [], false, null);
     }}
     onPendingOrders={() => {
      onSetSection('orders');
      void orderOps.refreshOrders('pending', [], false, null);
     }}
     onPastOrders={() => {
      onSetSection('orders');
      void orderOps.refreshOrders('past', [], false, null);
     }}
     onOrder={id => {
      onSetSection('orders');
      void orderOps.refreshOrders(orderOps.orderFilter, [], false, id);
     }}
     onNavigateSection={onSetSection}
    />
   ) : null}
   {section === 'overview' && profile?.stage === 'published' ? (
    <Stack gap="sm">
     <Row justifyContent="flex-start">
      <Button compact variant="tonal" expanded={showPublication} onPress={()=>setShowPublication(v=>!v)}>
       {showPublication?'إخفاء الفهرسة وجاهزية البحث':'المزيد: الفهرسة وجاهزية البحث'}
      </Button>
     </Row>
     {showPublication?<>
      <StorePublicationStatus
       client={client}
       session={session}
       storeId={selected.id}
       onFinanceDenied={onClearAgreementAccess}
       onOpenFinance={() => {
        onSetSection('finance');
       }}
       onOpenSettings={()=>{
        void openOverviewSettings('details');
       }}
      />
      <StoreSearchReadiness key={selected.id} client={client} storeId={selected.id}
       onRepair={next=>{void openOverviewSettings(next)}}/>
     </>:null}
    </Stack>
   ) : null}
   <SectionContent active={section === 'store'}>
    <StoreSettingsPanel
     key={`${scope ?? 'unverified'}:${selected.id}`}
     client={client}
     session={session}
     store={selected}
     settingsSection={settingsSection}
     onChangeSection={onChangeSettingsSection}
     profile={profile}
     availability={availability}
     activeServiceAreas={activeServiceAreas}
     availabilityVerified={!!availability && availabilityVerified}
     availabilityBlocked={!!pendingAvailability || !availabilityVerified}
     availabilityRecovery={
      <AvailabilityRecovery
       pending={pendingAvailability}
       verified={!!availability && availabilityVerified}
       busy={busy}
       onRecover={action => void availabilityOps.recoverAvailability(action)}
       onReload={() => void availabilityOps.reloadAvailability()}
      />
     }
     busy={busy}
     onProfileChange={onProfileChange}
     onSaveProfile={onSaveProfile}
     onReloadAreas={onReloadAreas}
     onSaveAvailability={availabilityOps.saveAvailability}
     onReadBranches={onReadBranches}
     onSaveBranch={onSaveBranch}
    />
   </SectionContent>
   <SectionContent active={section === 'catalog'}>
    {items ? (
     <CatalogPanel
      key={`catalogue-${selected.id}`}
      items={items}
      gtinAccess={{client, session, storeId: selected.id, active: section === 'catalog' && !logoutPending}}
      busy={busy}
      creationBlocked={!scope}
      onCatalogueChanged={catalog.refreshCatalogue}
      detail={stockDetail?.storeId === selected.id ? stockDetail : null}
      onStock={catalog.loadStock}
      active={section === 'catalog' && !logoutPending}
      stockRequest={catalogStockRequest?.scope === scope && catalogStockRequest?.storeId === selected.id ? catalogStockRequest.itemId : null}
      onStockRequestHandled={onStockRequestHandled}
      onCloseStock={onCloseStock}
      stockHistory={catalog.stockHistory}
      stockLocations={catalog.stockLocations}
      stockCounts={catalog.stockCounts}
      stockReceiving={catalog.stockReceiving}
      purchases={catalog.purchases}
      purchaseBatches={catalog.purchaseBatches}
      shipments={catalog.shipments}
      onUpdate={catalog.updateCatalogItem}
     />
    ) : (
     <Stack gap="sm">
      <Body color="warning" role="alert">تعذّر تحديث المنتجات والمخزون.</Body>
      <Button disabled={busy} onPress={onRefreshOrderStock}>تحديث المنتجات والمخزون</Button>
     </Stack>
    )}
   </SectionContent>
   {section==='reviews'&&!logoutPending?<StoreReviewsPanel key={selected.id} client={client} session={session} storeId={selected.id} busy={busy}/>:null}
   {section==='inquiries'&&!logoutPending?<StoreInquiryInbox key={`${selected.id}:${inquiryRequest?.revision??0}`} initialThread={inquiryRequest?.id} client={client} session={session} storeId={selected.id} busy={busy}
    onOrder={id=>{onSetSection('orders');void orderOps.refreshOrders(orderOps.orderFilter,[],false,id)}}/>:null}
   <SectionContent active={section === 'orders'}>
    <Stack gap="lg">
     {orders ? (
      <OrdersPanel
       client={client}
       session={session}
       storeId={selected.id}
       key={selected.id}
       orders={orders === 'unavailable' ? null : orders}
       attentionRevision={orderSummary.revision}
       attentionActive={section === 'orders' && !logoutPending}
       filter={orderOps.orderFilter}
       onFilter={filter => orderOps.refreshOrders(filter, [], false, null)}
       lookup={orderOps.orderLookup}
       conversationLookup={orderOps.conversationLookup}
       onLookup={id => orderOps.refreshOrders(orderOps.orderFilter, orderOps.orderCutoffs, false, id)}
       onCloseLookup={() => orderOps.refreshOrders(orderOps.orderFilter, orderOps.orderCutoffs, false, null)}
       onNewer={orderOps.orderLookup === null && orderOps.orderCutoffs.length ? () => orderOps.refreshOrders(orderOps.orderFilter, orderOps.orderCutoffs.slice(0, -1), false) : undefined}
       onOlder={
        orderOps.orderLookup === null && orderOps.moreOrders && Array.isArray(orders) && orders.length
         ? () => {
            const last = orders.at(-1)?.id;
            if (last !== undefined) void orderOps.refreshOrders(orderOps.orderFilter, [...orderOps.orderCutoffs, last], false);
           }
         : undefined
       }
       pickupEnabled={availabilityVerified ? availability?.pickupEnabled : undefined}
       busy={busy}
       onRefresh={() => {
        orderSummary.refresh();
        void orderOps.refreshOrders();
       }}
       onDispatchCaptain={orderOps.dispatchCaptain}
       onTransition={orderOps.transitionStoreOrder}
       onAcknowledgeReview={orderOps.acknowledgeReview}
       onRecordReturn={orderOps.recordReturn}
      />
     ) : null}
     {section==='orders'&&!logoutPending?<Stack gap="sm">
      <Row justifyContent="flex-start">
       <Button compact variant="tonal" expanded={showOrderSupport} onPress={()=>setShowOrderSupport(v=>!v)}>
        {showOrderSupport?'إخفاء دعم الطلبات':'المزيد: دعم الطلبات'}
       </Button>
      </Row>
      {showOrderSupport?<StoreSupportPanel key={selected.id} client={client} session={session} storeId={selected.id} blocked={busy}/>:null}
     </Stack>:null}
    </Stack>
   </SectionContent>
   <SectionContent active={section === 'promotions'}>
    <MarketingWorkspace
     key={`marketing-${selected.id}`}
     active={section === 'promotions' && !logoutPending}
     client={client}
     session={session}
     storeId={selected.id}
     storeName={selected.name}
     disabled={busy}
     onOpenStock={id => {
      void onOpenCatalog(id);
     }}
     onOpenOrders={() => {
      onSetSection('orders');
      void orderOps.refreshOrders('all', [], false, null);
     }}
    />
   </SectionContent>
   <SectionContent active={section === 'finance'}>
    {profile?.stage === 'published' ? (
     <StoreAgreementReadiness
      client={client}
      session={session}
      storeId={selected.id}
      active={section === 'finance'}
      onDenied={onClearAgreementAccess}
     />
    ) : null}
    <FinancePanel
     key={`finance-${selected.id}`}
     wallets={wallets}
     walletState={walletState}
     busy={busy}
     onWallets={onRefreshWallets}
     versions={agreements?.storeId === selected.id ? agreements.versions : null}
     failure={agreementFailure?.storeId === selected.id ? agreementFailure.reason : null}
     onLoad={onLoadAgreements}
     onConsent={onConsentAgreement}
    >
    <Row justifyContent="flex-start">
     <Button compact variant="tonal" expanded={showFinanceExtras} onPress={()=>setShowFinanceExtras(v=>!v)}>
      {showFinanceExtras?'إخفاء الأدوات المالية الإضافية':'المزيد: العمولات، تمويل التوصيل، الاشتراكات، والدفتر الخاص'}
     </Button>
    </Row>
    {showFinanceExtras?<>
     {section === 'finance' && !logoutPending && scope ? <StorePickupCommissionPanel key={scope} client={client} session={session} scope={scope}/> : null}
     {section === 'finance' && !logoutPending ? <StoreDeliveryFundingPanel
      client={client} session={session} storeId={selected.id}
     /> : null}
     <StoreSubscriptionBillingPanel
      key={`subscription-billing-${selected.id}`}
      client={client}
      session={session}
      storeId={selected.id}
      active={section === 'finance' && !logoutPending}
     />
     {scope ? <MerchantPrivateBookPanel
      key={scope}
      ownerKey={scope}
      client={client}
      session={session}
      active={section === 'finance' && !logoutPending}
     /> : null}
    </>:null}
    </FinancePanel>
   </SectionContent>
   <SectionContent active={section === 'staff'}>
    <Row gap="xs">
     <Button flex={1} compact selected={staffTab==='permissions'} variant={staffTab==='permissions'?'tonal':'secondary'} onPress={()=>setStaffTab('permissions')}>
      صلاحيات لوحة المتجر
     </Button>
     <Button flex={1} compact selected={staffTab==='employees'} variant={staffTab==='employees'?'tonal':'secondary'} onPress={()=>setStaffTab('employees')}>
      سجل الموظفين
     </Button>
    </Row>
    {staffTab==='permissions'?<StoreStaffPanel
     key={`staff-${selected.id}`}
     active={section === 'staff' && !logoutPending}
     client={client}
     session={session}
     storeId={selected.id}
     disabled={busy}
    />:<StoreEmployeesPanel
     key={`employees-${selected.id}`}
     active={section === 'staff' && !logoutPending}
     client={client}
     session={session}
     storeId={selected.id}
     disabled={busy}
    />}
   </SectionContent>
   <SectionContent active={section === 'reservations' && reservationEligible}>
    {reservationEligible && !logoutPending ? <MerchantReservationsPanel key={selected.id} client={client} session={session} storeId={selected.id} disabled={busy} /> : null}
   </SectionContent>
   <SectionContent active={section === 'captains'}>
    {captains ? <CaptainsPanel captains={captains} busy={busy} onSetCaptain={onSetStoreCaptain} /> : null}
   </SectionContent>
  </>
 );
}
