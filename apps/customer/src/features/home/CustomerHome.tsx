import type {
ActiveServiceArea,
CustomerAddress,
ReviewedCheckout,
Session,
WalletBalance,
} from "@bthwani/api-client";
import { formatMoney,ServiceError } from "@bthwani/api-client";
import Feather from "@expo/vector-icons/Feather";
import { Body,Button,EmptyState,SectionTitle,Stack } from "@bthwani/ui-expo/components";
import { useDesignTheme } from "@bthwani/ui-expo/theme";
import { DeliveryBoard,partialBoardRead,type Client } from "@bthwani/ui-expo/delivery-board";
import { router,useGlobalSearchParams,usePathname } from "expo-router";
import { useState } from "react";
import {CustomerMobileNavigation} from "./CustomerNavigation";
import {CustomerCartDock,CustomerCartDockProvider} from './CustomerCartDock';
import {CustomerBrowsingHeader} from './CustomerBrowsingLocation';
import {visibleBrowsingLocation,type BrowsingLocation} from './browsing-location';
import {CustomerAppearanceSettings} from "../account/CustomerAppearanceSettings";
import {CustomerAccountLinks} from "../account/CustomerAccountLinks";
import {OrderQualificationPanel} from "../account/OrderQualificationPanel";
import {WalletReceiptLookup} from "../account/WalletReceiptLookup";
import {WalletChangePanel} from "../account/WalletChangePanel";
import { AddressesPanel } from "../addresses/AddressesPanel";
import { useCartDraftBook } from "../cart/useCartDraftBook";
import { Market } from "../discovery/Market";

import { CustomerOrderReceipt,openOrderReceipt } from "../orders/CustomerOrderReceipt";
import { CustomerConversation } from "../orders/CustomerConversation";
import { CustomerSupportPage } from "../support/CustomerSupportPage";
import {clearCustomerSupportDrafts} from "../support/CustomerSupport";
import { ParcelsContent } from "../logistics/ParcelsPanel";
import { RidesContent } from "../mobility/RidesPanel";
import { CustomerShoppingPage } from "../shopping/CustomerShoppingPage";
import {CustomerArrivalInbox} from "../orders/CustomerArrivalInbox";
import { CustomerOrders,type OrderFilter } from "../orders/CustomerOrders";

type Account = {
  wallet: WalletBalance[];
  attempts: ReviewedCheckout[];
  journey: Awaited<ReturnType<Client["checkoutJourney"]>>;
  journeyHistory: Awaited<ReturnType<Client["checkoutJourneyHistory"]>>;
  addresses: CustomerAddress[];
  addressesReady: boolean;
  serviceAreas: ActiveServiceArea[];
  serviceAreasReady: boolean;
  unavailable: string[];
};
// These workspaces own their reads. The board still verifies the account first.
async function loadVerifiedWorkspace(): Promise<null[]> {
  return [null];
}
async function loadCustomer(
  client: Client,
  session: Session,
): Promise<Account[] | import("@bthwani/ui-expo/delivery-board").PartialBoardRead<Account>> {
  const [wallet, attempts, journey, journeyHistory, addresses, serviceAreas] = await Promise.allSettled([
    client.wallet(session),
    client.listCheckoutAttempts(session),
    client.checkoutJourney(session),
    client.checkoutJourneyHistory(session),
    client.customerAddresses(session),
    client.listActiveServiceAreas(),
  ]);
  const unavailable = [
    wallet.status === "rejected" ? "المحفظة" : null,
    attempts.status === "rejected" ? "محاولات الشراء" : null,
    journey.status === "rejected" ? "استعادة مراجعة السلال" : null,
    journeyHistory.status === "rejected" ? "سجل مراجعات السلال" : null,
  ].filter((value): value is string => value !== null);
  const rejected = [wallet, attempts, journey, journeyHistory, addresses].filter(result=>result.status==='rejected');
  const fatal = rejected.find(result=>{
    const error=result.reason;
    return error instanceof ServiceError?![502,503,504].includes(error.status):!(error instanceof TypeError);
  });
  if(fatal)throw fatal.reason;
  const data = [
    {
      wallet: wallet.status === "fulfilled" ? wallet.value : [],
      attempts: attempts.status === "fulfilled" ? attempts.value : [],
      journey: journey.status === "fulfilled" ? journey.value : null,
      journeyHistory: journeyHistory.status === "fulfilled" ? journeyHistory.value : [],
      addresses: addresses.status === "fulfilled" ? addresses.value : [],
      addressesReady: addresses.status === "fulfilled",
      serviceAreas: serviceAreas.status === "fulfilled" ? serviceAreas.value : [],
      serviceAreasReady: serviceAreas.status === "fulfilled",
      unavailable,
    },
  ];
  const [firstFailure] = rejected;
  return firstFailure?partialBoardRead(data,firstFailure.reason):data;
}
export default function Customer() {
  const theme = useDesignTheme();
  const draftBook = useCartDraftBook();
  const [browsingLocation,setBrowsingLocation]=useState<BrowsingLocation|null>(null);
  const [orderFilter, setOrderFilter] = useState<OrderFilter>("all");
  const [orderPages, setOrderPages] = useState<{scope:string; cursors:number[]}|null>(null);
  const pathname = usePathname();
  const routeSegment = pathname.split('/').filter(Boolean)[0];
  const { order,fromBasket,orders:qOrders,subscriptions:qSubscriptions,cart:qCart,browse,search:qSearch,favorites,account:qAccount,accountSection,conversation,supportOrder,support:qSupport,parcels:qParcels,rides:qRides,shopping,id,shop } = useGlobalSearchParams<{order?:string;fromBasket?:string;orders?:string;subscriptions?:string;cart?:string;browse?:string;search?:string;favorites?:string;account?:string;accountSection?:string;conversation?:string;supportOrder?:string;support?:string;parcels?:string;rides?:string;shopping?:string;id?:string;shop?:string}>();
  const orders = qOrders ?? (routeSegment === 'orders' ? '1' : undefined);
  const subscriptions = qSubscriptions ?? (routeSegment === 'subscriptions' ? '1' : undefined);
  const searchMode = qSearch === '1';
  const cart = qCart ?? (routeSegment === 'cart' ? '1' : undefined);
  const account = qAccount ?? (routeSegment === 'account' ? '1' : undefined);
  const support = qSupport ?? (routeSegment === 'support' ? '1' : undefined);
  const parcels = qParcels ?? (routeSegment === 'parcels' ? '1' : undefined);
  const rides = qRides ?? (routeSegment === 'rides' ? '1' : undefined);
  const cartCount=Object.values(draftBook.drafts.stores).filter(items=>Object.keys(items).length>0).length;
  const page=id!==undefined||shop!==undefined?'browse':account==='1'?'account':orders==='1'?'orders':subscriptions==='1'?'subscriptions':cart==='1'?'cart':favorites==='1'?'favorites':browse==='1'?'browse':'market';
  const showOrders=page==='orders';
  const showSubscriptions=page==='subscriptions';
  const accountPanel=page==='account'&&(accountSection==='addresses'||accountSection==='wallet'||accountSection==='appearance')?accountSection:null;
  const storeRoute=id!==undefined||shop!==undefined;
  const onLogout=()=>{setBrowsingLocation(null);clearCustomerSupportDrafts();draftBook.forget();setOrderFilter("all");setOrderPages(null);};
  if(order!==undefined)return <CustomerOrderReceipt key={String(order)} rawID={order} onLogout={onLogout} book={draftBook} fromBasket={fromBasket==='1'}/>;
  if(conversation!==undefined)return <CustomerConversation key={String(conversation)} rawID={conversation} onLogout={onLogout}/>;
  if(supportOrder!==undefined){
    const id=typeof supportOrder==='string'&&/^[1-9][0-9]*$/.test(supportOrder)?Number(supportOrder):Number.NaN;
    if(!Number.isSafeInteger(id))return (
      <Stack padding="lg">
        <Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg" gap="md">
          <Body role="alert" color="warning">رابط دعم الطلب غير صالح.</Body>
          <Button variant="secondary" onPress={()=>router.replace('/')}>العودة إلى الرئيسية</Button>
        </Stack>
      </Stack>
    );
    return <CustomerSupportPage key={String(id)} orderId={id} onLogout={onLogout}/>;
  }
  if(support!==undefined)return <CustomerSupportPage onLogout={onLogout}/>;
  if(shopping==='1')return <CustomerShoppingPage onLogout={onLogout}/>;


  return (
    <CustomerCartDockProvider><DeliveryBoard<Account|null> showAccountSecurity={!accountPanel}
      workspaceNotices={(client,session)=><CustomerArrivalInbox key={client.context(session)} client={client} session={session} onOpen={openOrderReceipt}/>}
      workspaceHeader={(client,session,scope)=>storeRoute||searchMode?null:<CustomerBrowsingHeader client={client} session={session} scope={scope} page={page} cartCount={cartCount}
       location={browsingLocation} onChange={setBrowsingLocation}/>}
      workspaceFooter={<><CustomerCartDock/>{storeRoute?null:<CustomerMobileNavigation page={page} cartCount={cartCount}/>}</>}
      workspacePage={showOrders||showSubscriptions||parcels!==undefined||rides!==undefined} workspaceAccount={account==='1'}
      enrollmentRole="customer"
      title={showOrders?'طلباتي':showSubscriptions?'الاشتراكات':'المتاجر'}
      subtitle={showOrders?'تابع الطلبات واستلم الإيصالات وتواصل بشأنها.':showSubscriptions?'تفاصيل الباقات والعروض عند تفعيلها.':'اختر منتجاتك وتابع طلبك حتى الاستلام.'}
      empty="لا توجد طلبات بعد."
      market={(api, scope, busy, commit, rows, draftOwner, canEditDraft, session, retryRead) => showOrders||showSubscriptions||account==='1'||parcels!==undefined||rides!==undefined?null:(
        <Market
          page={page}
          searchMode={searchMode}
          pending={scope ? (rows?.[0]?.attempts ?? []) : []}
          journey={scope ? (rows?.[0]?.journey ?? null) : null}
          journeyHistory={scope ? (rows?.[0]?.journeyHistory ?? []) : []}
          api={api}
          session={scope?session:undefined}
          scope={scope}
          busy={busy}
          commit={commit}
          owner={draftOwner}
          canEditDraft={canEditDraft}
          canCheckout={!scope||!!rows?.[0]&&!rows[0].unavailable.includes("محاولات الشراء")}
          onRetryCheckoutRead={retryRead}
          browsingLocation={visibleBrowsingLocation(browsingLocation,scope)} onBrowsingLocation={setBrowsingLocation}
          draftBook={draftBook}
          savedAddresses={scope ? (rows?.[0]?.addresses ?? []) : []}
        />
      )}
      load={showOrders||showSubscriptions||parcels!==undefined||rides!==undefined?loadVerifiedWorkspace:loadCustomer}
      onLogout={onLogout}
      render={(rows, send, busy, commit, reader) =>
        showSubscriptions?(
          <Stack gap="md" testID="customer-subscriptions">
            <EmptyState
              icon={<Feather name="award" size={24} color={theme.accent}/>}
              role="status"
              title="الاشتراكات غير مفعّلة حاليًا"
              description="لا توجد باقات اشتراك أو تجديد تلقائي نشطة في حسابك الآن. عند اعتماد الشروط والأسعار ستظهر هنا بوضوح قبل أي موافقة."
              action={<Button variant="secondary" onPress={()=>router.replace('/')}>تصفح المتاجر</Button>}/>
          </Stack>
        ):parcels!==undefined||rides!==undefined?(
          <Stack gap="lg">
            <SectionTitle>{parcels!==undefined?'وصل لي':'نقل الركاب'}</SectionTitle>
            <Button variant="ghost" onPress={()=>router.replace('/')}>العودة إلى المتاجر</Button>
            {reader.scope?(parcels!==undefined?
              <ParcelsContent key={reader.scope} client={reader.client} session={reader.session} scope={reader.scope}/>:
              <RidesContent key={reader.scope} client={reader.client} session={reader.session} scope={reader.scope}/>):null}
          </Stack>
        ):showOrders?(reader.scope?<CustomerOrders key={reader.scope} client={reader.client} session={reader.session} filter={orderFilter} onFilter={setOrderFilter}
          cursors={orderPages?.scope===reader.scope?orderPages.cursors:[]}
          setCursors={update=>setOrderPages(previous=>{
            const cursors=previous&&previous.scope===reader.scope?previous.cursors:[];
            return {scope:reader.scope??'',cursors:typeof update==='function'?update(cursors):update};
          })}
          onReceipt={openOrderReceipt} send={send} busy={busy} book={draftBook} scope={reader.scope}/>:null):
        account!=='1'?null:rows.filter((row):row is Account=>row!==null).map(({ wallet, addresses, addressesReady, serviceAreas, serviceAreasReady, unavailable }) => {
          return (
            <Stack key="account" gap="md">
              {accountPanel?<Button variant="ghost" onPress={()=>router.replace({pathname:'/',params:{account:'1'}})}>العودة إلى إدارة الحساب</Button>:null}
              {!accountPanel?<CustomerAccountLinks onOpen={destination=>{
               if(destination==='addresses'||destination==='wallet'||destination==='appearance')router.push({pathname:'/',params:{account:'1',accountSection:destination}});
               else if(destination==='orders')router.push({pathname:'/',params:{orders:'1'}});
               else router.push({pathname:'/',params:{support:'1'}});
              }}/>:null}
              {!accountPanel?<Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg" gap="md">
               <SectionTitle>خدمات بثواني</SectionTitle>
               <Button variant="secondary" onPress={()=>router.replace({pathname:'/',params:{parcels:'1'}})}>وصل لي</Button>
               <Button variant="secondary" onPress={()=>router.replace({pathname:'/',params:{rides:'1'}})}>خدمة نقل الركاب</Button>
               <Button variant="secondary" onPress={()=>router.replace({pathname:'/',params:{shopping:'1'}})}>التسوق العالمي المساعد</Button>
              </Stack>:null}
              {!accountPanel&&reader.scope?<OrderQualificationPanel key={reader.scope} client={reader.client} session={reader.session}/>:null}
              {accountPanel==='appearance'?<CustomerAppearanceSettings/>:null}
              {(!accountPanel||accountPanel==='addresses')?<AddressesPanel
                key={reader.scope??'unlinked'}
                client={reader.scope?reader.client:undefined}
                session={reader.scope?reader.session:undefined}
                addresses={addresses}
                addressesReady={addressesReady}
                serviceAreas={serviceAreas}
                serviceAreasReady={serviceAreasReady}
                busy={busy}
                commit={commit}
              />:null}

              {unavailable.length ? (
                <Stack
                  gap="xs"
                  background="warningSurface"
                  padding="md"
                  radius="card"
                >
                  <Body role="status">
                    تعذرت قراءة {unavailable.join("، ")}. البيانات المتاحة أدناه
                    ما زالت معروضة. استخدم تحديث الآن لإعادة القراءة.
                  </Body>
                </Stack>
              ) : null}
              {(!accountPanel||accountPanel==='wallet')?<Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg" gap="sm">
               <SectionTitle>المحفظة</SectionTitle>
               {wallet.length?wallet.map((w) => (
                <Body key={w.accountId}>
                  الرصيد المتاح {formatMoney(w.balanceMinor,w.currency)}
                </Body>
               )):!unavailable.includes("المحفظة")?<Body color="muted">لا يوجد رصيد متاح حاليًا.</Body>:null}
              </Stack>:null}
              {(!accountPanel||accountPanel==='wallet')&&reader.scope?<WalletReceiptLookup key={reader.scope} client={reader.client} session={reader.session}/>:null}
              {(!accountPanel||accountPanel==='wallet')&&reader.scope?<WalletChangePanel key={reader.scope} scope={reader.scope} client={reader.client} session={reader.session}/>:null}
            </Stack>
          );
        })
      }
    /></CustomerCartDockProvider>
  );
}
