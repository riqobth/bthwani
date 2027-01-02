import {CustomerNotifications} from '../discovery/CustomerNotifications';
import type {
ActiveServiceArea,
BasketReminderItem,
CustomerAddress,
ReviewedCheckout,
Session,
WalletBalance,
} from "@bthwani/api-client";
import { formatMoney,ServiceError } from "@bthwani/api-client";
import { Body,Button,Row,SectionTitle,Stack } from "@bthwani/ui/components";
import { DeliveryBoard,partialBoardRead,type Client } from "@bthwani/ui/delivery-board";
import { router,useGlobalSearchParams,usePathname } from "expo-router";
import { useEffect,useRef,useState } from "react";
import {Platform} from 'react-native';
import {layout} from '@bthwani/design-system';
import * as SecureStore from 'expo-secure-store';
import {VerifiedBasketReminder} from "../checkout/VerifiedBasketReminder";
import {BasketReminderRestore} from "../checkout/BasketReminderRestore";
import {clearBasketReminderCommands} from "../checkout/BasketReminderControl";
import {CustomerMobileNavigation} from "./CustomerNavigation";
import {CustomerCartDock,CustomerCartDockProvider} from './CustomerCartDock';
import {CustomerBrowsingHeader} from './CustomerBrowsingLocation';
import {visibleBrowsingLocation,type BrowsingLocation} from './browsing-location';
import {AccountAppearanceRow} from '@bthwani/ui/device-appearance';
import {CustomerAccountLinks,type AccountDestination} from "../account/CustomerAccountLinks";
import {CustomerDeliverySubscriptions} from "../promotions/delivery/CustomerDeliverySubscriptions";
import {OrderQualificationPanel} from "../account/OrderQualificationPanel";
import {CustomerWalletTools} from "../account/CustomerWalletTools";
import { AddressesPanel } from "../addresses/AddressesPanel";
import { useCartDraftBook } from "../cart/useCartDraftBook";
import { StoreWorkspace } from "../discovery/StoreWorkspace";

import { CustomerOrderReceipt,openOrderReceipt } from "../orders/CustomerOrderReceipt";
import { DraftOrderReview } from "../orders/DraftOrderReview";
import { CustomerConversation } from "../orders/CustomerConversation";
import { CustomerSupportPage } from "../support/CustomerSupportPage";
import {clearCustomerSupportDrafts} from "../support/CustomerSupport";
import { ParcelsContent } from "../logistics/ParcelsPanel";
import { RidesContent } from "../mobility/RidesPanel";
import { CustomerShoppingPage } from "../shopping/CustomerShoppingPage";
import { CustomerReservationsContent } from "../reservations/CustomerReservationsContent";
import { CustomerClassifiedsContent } from "../classifieds/CustomerClassifiedsContent";
import {CustomerArrivalInbox} from "../orders/CustomerArrivalInbox";
import { CustomerOrders,type OrderFilter } from "../orders/CustomerOrders";
import {canRestoreCustomerServicePreference,customerServiceRoute,isIncompleteCustomerServiceRoute,parseCustomerServiceKey,type CustomerServiceKey} from './customer-service-selection';

const customerServicePreferenceKey='bthwani.customer.preferred-service.v1';
const customerServiceStorageOptions={keychainAccessible:SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY};
async function readCustomerServicePreference():Promise<CustomerServiceKey|null>{
 try{
  const value=Platform.OS==='web'?globalThis.localStorage.getItem(customerServicePreferenceKey):
   await SecureStore.getItemAsync(customerServicePreferenceKey,customerServiceStorageOptions);
  return parseCustomerServiceKey(value);
 }catch{return null}
}
function writeCustomerServicePreference(service:CustomerServiceKey):Promise<void>{
 if(Platform.OS==='web'){
  try{globalThis.localStorage.setItem(customerServicePreferenceKey,service)}catch{/* Preference storage is optional. */}
  return Promise.resolve();
 }
 return SecureStore.setItemAsync(customerServicePreferenceKey,service,customerServiceStorageOptions).then(()=>undefined,()=>undefined);
}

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
): Promise<Account[] | import("@bthwani/ui/delivery-board").PartialBoardRead<Account>> {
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
  const [preferredService,setPreferredService]=useState<CustomerServiceKey>('shopping');
  const serviceSelectionRevision=useRef(0);
  const preferenceWrites=useRef(Promise.resolve());
  const draftBook = useCartDraftBook();
  const [basketRestore,setBasketRestore]=useState<{scope:string;items:BasketReminderItem[];fromNotifications?:boolean}|null>(null);
  const [browsingLocation,setBrowsingLocation]=useState<BrowsingLocation|null>(null);
  const [orderFilter, setOrderFilter] = useState<OrderFilter>("all");
  const [orderPages, setOrderPages] = useState<{scope:string; cursors:number[]}|null>(null);
  const pathname = usePathname();
  const routeParts = pathname.split('/').filter(Boolean);
  const routeSegment = routeParts[0];
  const searchParams = useGlobalSearchParams<{order?:string;fromBasket?:string;fromNotifications?:string;orders?:string;subscriptions?:string;cart?:string;browse?:string;search?:string;favorites?:string;account?:string;accountSection?:string;conversation?:string;supportOrder?:string;supportRide?:string;rideSafety?:string;supportCase?:string;warrantyItem?:string;supportStore?:string;supportOffer?:string;support?:string;parcels?:string;rides?:string;market?:string;reservations?:string;reservationStoreId?:string;reservationOfferId?:string;shopping?:string;from?:string;id?:string;savedLists?:string;basketReminderRestore?:string;token?:string}>();
  const {order,fromBasket,fromNotifications,orders:qOrders,subscriptions:qSubscriptions,cart:qCart,browse,search:qSearch,favorites,account:qAccount,accountSection,conversation,supportOrder,supportRide,rideSafety,supportCase,warrantyItem,supportStore,supportOffer,support:qSupport,parcels:qParcels,rides:qRides,market:qMarket,reservations:qReservations,reservationStoreId,reservationOfferId,shopping,from,id,savedLists,basketReminderRestore,token:qToken}=searchParams;
  const reservationDirectParamsPresent=reservationStoreId!==undefined||reservationOfferId!==undefined;
  const canonicalRouteId=(value:string|undefined)=>value&&/^[1-9][0-9]*$/.test(value)&&Number.isSafeInteger(Number(value))?Number(value):undefined;
  const reservationDirectStoreId=canonicalRouteId(reservationStoreId);
  const reservationDirectOfferId=canonicalRouteId(reservationOfferId);
  const reservationDirectOffer=reservationDirectStoreId&&reservationDirectOfferId?{storeId:reservationDirectStoreId,offerId:reservationDirectOfferId}:undefined;
  const reservationDirectOfferInvalid=reservationDirectParamsPresent&&!reservationDirectOffer;
  const restorePreferenceOnOpen=useRef(canRestoreCustomerServicePreference(pathname,searchParams));
  useEffect(()=>{
    if(isIncompleteCustomerServiceRoute({market:qMarket,reservations:qReservations},pathname))router.replace('/');
  },[qMarket,qReservations,pathname]);
  useEffect(()=>{
    let live=true;
    const revision=serviceSelectionRevision.current;
    void readCustomerServicePreference().then(service=>{
      if(!live||service===null||serviceSelectionRevision.current!==revision)return;
      setPreferredService(service);
      if(restorePreferenceOnOpen.current&&service!=='shopping')router.replace(customerServiceRoute(service));
    });
    return()=>{live=false};
  },[]);
  function selectCustomerService(service:CustomerServiceKey){
    const revision=++serviceSelectionRevision.current;
    setPreferredService(service);
    if(Platform.OS==='web')void writeCustomerServicePreference(service);
    else preferenceWrites.current=preferenceWrites.current.catch(()=>undefined).then(()=>{
      if(serviceSelectionRevision.current===revision)return writeCustomerServicePreference(service);
    });
    router.replace(customerServiceRoute(service));
  }
  const draftOrderToken = routeSegment === 'draft-orders' ? (qToken ?? routeParts[1]) : undefined;
  const orders = qOrders ?? (routeSegment === 'orders' ? '1' : undefined);
  const subscriptions = qSubscriptions ?? (routeSegment === 'subscriptions' ? '1' : undefined);
  const searchMode = qSearch === '1';
  const cart = qCart ?? (routeSegment === 'cart' ? '1' : undefined);
  const account = qAccount ?? (routeSegment === 'account' ? '1' : undefined);
  const support = qSupport ?? (routeSegment === 'support' ? '1' : undefined);
  const parcels = qParcels ?? (routeSegment === 'parcels' ? '1' : undefined);
  const rides = qRides ?? (routeSegment === 'rides' ? '1' : undefined);
  const market=qMarket ?? (routeSegment==='market'?'1':undefined);
  const reservations=qReservations ?? (routeSegment==='reservations'?'1':undefined);
  const currentCustomerService:CustomerServiceKey=rides!==undefined?'rides':market!==undefined?'market':reservations!==undefined?'reservations':preferredService;
  const cartCount=Object.values(draftBook.drafts.stores).filter(items=>Object.keys(items).length>0).length;
  const page=id!==undefined?'browse':savedLists==='1'?(from==='cart'?'cart':'account'):account==='1'?'account':orders==='1'?'orders':subscriptions==='1'?'subscriptions':cart==='1'?'cart':favorites==='1'?'favorites':browse==='1'?'browse':'home';
  const showOrders=page==='orders';
  const showSubscriptions=page==='subscriptions';
  const accountPanel=page==='account'&&(accountSection==='addresses'||accountSection==='wallet'||accountSection==='security'||accountSection==='offerAlerts')?accountSection:null;
  function openAccountDestination(destination:AccountDestination){
    if(destination==='orders')router.push({pathname:'/',params:{orders:'1'}});
    else if(destination==='subscriptions')router.push({pathname:'/',params:{subscriptions:'1'}});
    else if(destination==='favorites'||destination==='savedLists')router.push({pathname:'/',params:{[destination]:'1',from:'more'}});
    else if(destination==='support'||destination==='parcels'||destination==='rides'||destination==='shopping')router.push({pathname:'/',params:{[destination]:'1',from:'more'}});
    else router.push({pathname:'/',params:{account:'1',accountSection:destination}});
  }
  const storeRoute=id!==undefined;
  const onLogout=()=>{clearBasketReminderCommands();setBasketRestore(null);setBrowsingLocation(null);clearCustomerSupportDrafts();draftBook.forget();setOrderFilter("all");setOrderPages(null);};
  if(order!==undefined)return <CustomerOrderReceipt key={String(order)} rawID={order} onLogout={onLogout} book={draftBook} fromBasket={fromBasket==='1'} fromNotifications={fromNotifications==='1'}/>;
  if(draftOrderToken!==undefined)return <DraftOrderReview key={String(draftOrderToken)} token={String(draftOrderToken)} onLogout={onLogout}/>;
  if(conversation!==undefined)return <CustomerConversation key={String(conversation)} rawID={conversation} onLogout={onLogout} fromNotifications={fromNotifications==='1'}/>;
  if(supportOffer!==undefined||supportStore!==undefined){
    const offer=supportOffer&&/^[1-9][0-9]*$/.test(supportOffer)?Number(supportOffer):Number.NaN;
    const store=supportStore&&/^[1-9][0-9]*$/.test(supportStore)?Number(supportStore):Number.NaN;
    if(!Number.isSafeInteger(offer)||!Number.isSafeInteger(store))return <Body role="alert">رابط بلاغ المنتج غير صالح.</Body>;
    return <CustomerSupportPage key={String(store)+':'+String(offer)} productOffer={{storeId:store,offerId:offer}} onLogout={onLogout}/>;
  }
  if(supportCase!==undefined){
    const caseId=/^[1-9][0-9]*$/.test(supportCase)?Number(supportCase):Number.NaN;
    if(!Number.isSafeInteger(caseId))return <Body role="alert">رابط حالة الدعم غير صالح.</Body>;
    return <CustomerSupportPage key={caseId} caseId={caseId} onLogout={onLogout} fromNotifications={from==='notifications'}/>;
  }
  if(supportRide!==undefined){
    const rideId=/^[1-9][0-9]*$/.test(supportRide)?Number(supportRide):Number.NaN;
    if(!Number.isSafeInteger(rideId))return <Body role="alert">رابط دعم الرحلة غير صالح.</Body>;
    return <CustomerSupportPage key={String(rideId)+':'+String(rideSafety==='1')} rideId={rideId} rideSafety={rideSafety==='1'} onLogout={onLogout}/>;
  }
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
    const item=warrantyItem===undefined?undefined:/^[1-9][0-9]*$/.test(warrantyItem)?Number(warrantyItem):Number.NaN;
    if(item!==undefined&&!Number.isSafeInteger(item))return <Body role="alert">رابط الضمان غير صالح.</Body>;
    return <CustomerSupportPage key={String(id)+':'+String(item)} orderId={id} warrantyItemId={item} onLogout={onLogout}/>;
  }
  if(support!==undefined)return <CustomerSupportPage onLogout={onLogout} fromMore={from==='more'} fromNotifications={from==='notifications'}/>;
  if(shopping==='1')return <CustomerShoppingPage onLogout={onLogout} fromMore={from==='more'}/>;


  return (
    <CustomerCartDockProvider><DeliveryBoard<Account|null> showAccountSecurity={accountPanel==='security'} showLogout={!accountPanel&&parcels===undefined}
      showRefresh={!showSubscriptions&&(page!=='account'||accountPanel==='addresses'||accountPanel==='wallet')}
      workspaceNotices={parcels!==undefined?undefined:(client,session)=><CustomerArrivalInbox key={client.context(session)} client={client} session={session} onOpen={openOrderReceipt}/>}
      workspaceHeader={parcels!==undefined?<></>:(client,session,scope)=>storeRoute||searchMode?null:<CustomerBrowsingHeader client={client} session={session} scope={scope} page={page} cartCount={cartCount}
       currentService={currentCustomerService} onSelectService={selectCustomerService}
       location={browsingLocation} onChange={setBrowsingLocation} accountSectionOpen={!!accountPanel} mapBackground={rides!==undefined}/>}
      floatingFooter={!storeRoute&&parcels!=="1"}
      workspaceFullscreen={rides!==undefined||parcels==="1"}
      workspaceFooter={parcels==="1"?null:<><CustomerCartDock/>{storeRoute?null:<CustomerMobileNavigation page={page} cartCount={cartCount} mapBackground={rides!==undefined}/>}</>}
      workspacePage={showOrders||showSubscriptions||parcels!==undefined||rides!==undefined||market!==undefined||reservations!==undefined||!!accountPanel} workspaceAccount={account==='1'&&(!accountPanel||accountPanel==='security')}
      enrollmentRole="customer"
      title={showOrders?'طلباتي':showSubscriptions?'الاشتراكات':market!==undefined?'السوق المفتوح':reservations!==undefined?'العروض والحجوزات':'المتاجر'}
      subtitle={showOrders?'تابع الطلبات واستلم الإيصالات وتواصل بشأنها.':showSubscriptions?'تفاصيل الباقات والعروض عند تفعيلها.':market!==undefined?'إعلانات شخصية مباشرة بين المستخدمين دون دفع أو توصيل عبر المنصة.':reservations!==undefined?'اختر العرض والموعد وأرسل طلبك للتاجر. لا يوجد دفع عند الإرسال.':'اختر منتجاتك وتابع طلبك حتى الاستلام.'}
      empty="لا توجد طلبات بعد."
      renderWorkspace={(api, scope, busy, commit, rows, draftOwner, canEditDraft, session, retryRead) => <>
       {market!==undefined?<CustomerClassifiedsContent key={scope??'guest'} client={api} session={session}/>:null}
       {reservations!==undefined?<CustomerReservationsContent key={`${scope??'guest'}:${reservationStoreId??''}:${reservationOfferId??''}`} client={api} session={session}
        directOffer={reservationDirectOffer} directOfferInvalid={reservationDirectOfferInvalid}/>:null}
       {currentCustomerService==='shopping'&&!showOrders&&!showSubscriptions&&parcels===undefined&&rides===undefined&&market===undefined&&reservations===undefined&&account!=='1'?<VerifiedBasketReminder client={api} session={session} scope={scope} owner={draftOwner} canEdit={canEditDraft} book={draftBook}/>:null}
       {currentCustomerService==='shopping'&&basketReminderRestore==='1'&&basketRestore&&basketRestore.scope===scope&&scope?
        <BasketReminderRestore key={scope} client={api} scope={scope} book={draftBook} items={basketRestore.items} busy={busy}
         onClose={()=>{setBasketRestore(null);router.replace({pathname:'/',params:basketRestore.fromNotifications?{account:'1',accountSection:'offerAlerts'}:{cart:'1'}})}}/>:
       showOrders||showSubscriptions||account==='1'||parcels!==undefined||rides!==undefined||market!==undefined||reservations!==undefined?null:(
        <StoreWorkspace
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
      )}</>}
      load={showOrders||showSubscriptions||parcels!==undefined||rides!==undefined||market!==undefined||reservations!==undefined||(account==='1'&&accountPanel!=='addresses'&&accountPanel!=='wallet'&&accountPanel!=='offerAlerts')?loadVerifiedWorkspace:loadCustomer}
      onLogout={onLogout}
      render={(rows, send, busy, commit, reader) =>
        market!==undefined?null:reservations!==undefined?null:showSubscriptions?<CustomerDeliverySubscriptions key={reader.scope??"guest"} client={reader.client} session={reader.scope?reader.session:undefined} scope={reader.scope}/>:rides!==undefined?(
          reader.scope?<RidesContent key={reader.scope} client={reader.client} session={reader.session} scope={reader.scope}/>:null
        ):parcels!==undefined?(
          <Stack flex={parcels==="1"?1:undefined} padding="md" gap="sm" maxWidth={layout.mobile.maxContent} alignSelf="center" width="100%">
            <Row alignItems="center" justifyContent="space-between" gap="sm">
              <SectionTitle>وصل لي</SectionTitle>
              <Row gap="xs">
                <Button compact variant="ghost" onPress={()=>router.replace({pathname:'/',params:{parcels:parcels==="1"?"history":"1",from:from??'shopping'}})}>
                  {parcels==="1"?"طلباتي السابقة":"طلب جديد"}
                </Button>
                <Button compact variant="ghost" onPress={()=>from==='more'?router.replace({pathname:'/',params:{account:'1'}}):selectCustomerService('shopping')}>{from==='more'?'رجوع':'المتاجر'}</Button>
              </Row>
            </Row>
            {reader.scope?<ParcelsContent key={reader.scope} client={reader.client} session={reader.session} scope={reader.scope} historyOnly={parcels==="history"}/>:null}
          </Stack>
        ):showOrders?(reader.scope?<Stack gap="md"><CustomerOrders key={reader.scope} client={reader.client} session={reader.session} filter={orderFilter} onFilter={setOrderFilter}
          cursors={orderPages?.scope===reader.scope?orderPages.cursors:[]}
          setCursors={update=>setOrderPages(previous=>{
            const cursors=previous&&previous.scope===reader.scope?previous.cursors:[];
            return {scope:reader.scope??'',cursors:typeof update==='function'?update(cursors):update};
          })}
          onReceipt={openOrderReceipt} send={send} busy={busy} book={draftBook} scope={reader.scope}
          onReminderOpen={items=>{setBasketRestore({scope:reader.scope??'',items});router.replace({pathname:'/',params:{basketReminderRestore:'1'}})}}/><OrderQualificationPanel key={'qualification:'+reader.scope} client={reader.client} session={reader.session}/></Stack>:null):
        accountPanel==='offerAlerts'?(reader.scope?<CustomerNotifications key={reader.scope} client={reader.client} session={reader.session} scope={reader.scope} onOrder={id=>openOrderReceipt(id,false,true)}
         onMessage={id=>router.replace({pathname:'/',params:{conversation:String(id),fromNotifications:'1'}})}
         onBasket={items=>{setBasketRestore({scope:reader.scope!,items,fromNotifications:true});router.replace({pathname:'/',params:{basketReminderRestore:'1'}})}}/>:null):
        account!=='1'?null:!accountPanel?(
          <CustomerAccountLinks onOpen={openAccountDestination} appearanceContent={<AccountAppearanceRow/>}/>
        ):(
          <Stack gap="md">
            {rows.filter((row):row is Account=>row!==null).map(({wallet,addresses,addressesReady,serviceAreas,serviceAreasReady,unavailable})=>
              <Stack key="account-details" gap="md">
                {accountPanel==='addresses'?<AddressesPanel
                  key={'addresses:'+(reader.scope??'unlinked')}
                  client={reader.scope?reader.client:undefined}
                  session={reader.scope?reader.session:undefined}
                  addresses={addresses} addressesReady={addressesReady}
                  serviceAreas={serviceAreas} serviceAreasReady={serviceAreasReady}
                  busy={busy} commit={commit}
                />:null}
                {unavailable.length?(
                  <Stack gap="xs" background="warningSurface" padding="md" radius="card">
                    <Body role="status">تعذرت قراءة {unavailable.join("، ")}. استخدم تحديث الآن لإعادة القراءة.</Body>
                  </Stack>
                ):null}
                {accountPanel==='wallet'?<>
                  <Stack background="surface" borderWidth={1} borderColor="border" radius="card" padding="lg" gap="sm">
                    <SectionTitle>المحفظة</SectionTitle>
                    {wallet.length?wallet.map(w=><Body key={w.accountId+':'+w.currency}>الرصيد المتاح {formatMoney(w.balanceMinor,w.currency)}</Body>):
                      !unavailable.includes("المحفظة")?<Body color="muted">لا يوجد رصيد متاح حاليًا.</Body>:null}
                  </Stack>
                  {reader.scope?<CustomerWalletTools key={'wallet-tools:'+reader.scope} scope={reader.scope} client={reader.client} session={reader.session}/>:null}
                </>:null}
              </Stack>
            )}
          </Stack>
        )
      }
    /></CustomerCartDockProvider>
  );
}
