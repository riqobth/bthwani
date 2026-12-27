import {applyBudgetPlan} from '../cart/budget-plan';
import {StoreMetadata} from './StoreMetadata';
import {PublicBannerBrowser} from './PublicBannerBrowser';
import {usePublicContentPage} from './usePublicContentFeed';
import {PublicCampaignBrowser,useFeaturedCampaigns} from './MarketingCampaigns';
import { formatMoney,ServiceError,type ActiveServiceArea,type CustomerAddress,type MeasuredQuantity,type MerchandisingBanner,type Offer,type PublishedStore,type Session,type ReviewedCheckout,type VariableOffer } from '@bthwani/api-client';
import { useProductDateTime } from '@bthwani/ui-expo/date-time';
import {confirmationFeedback} from '@bthwani/ui-expo/feedback';
import { Body,Button,ItemTitle,Loading,Row,Stack } from '@bthwani/ui-expo/components';
import type { Client,Commit } from '@bthwani/ui-expo/delivery-board';
import { uuid } from 'expo';
import { router,useGlobalSearchParams } from 'expo-router';
import { useCallback,useEffect,useRef,useState } from 'react';
import { addBundleToCart,draftQuantity,editLine,removeLine,retireReviewedCart,reviewCart,reviewLine,visibleDrafts,type Cart } from '../cart/cart';
import type { CartDraftBook } from '../cart/useCartDraftBook';
import type { CustomerPage } from '../home/CustomerNavigation';
import {serviceCities,type BrowsingLocation} from '../home/browsing-location';
import { BasketReview } from '../checkout/BasketReview';
import { recordRecoveredReviewOutcome,recordReviewOutcome,type BasketReviewFlow } from '../checkout/basket-review-flow';
import { openOrderReceipt } from '../orders/CustomerOrderReceipt';
import {CustomerOrderTabs} from '../orders/CustomerOrderTabs';
import { StoreRatingSummary } from '../stores/StoreRating';
import { StoreExperience } from '../stores/StoreExperience';
import { RecoveryPickup } from '../stores/RecoveryPickup';
import {type MeasuredPickup} from '../stores/measured-pickup';
import { FavoriteButton,FavoriteStores } from './FavoriteStores';
import {FavoriteOffers} from './FavoriteOffers';
import { MarketplaceResults } from './MarketplaceResults';
import {useMarketplaceProductSearch} from './MarketplaceProductSearch';
import { acceptsOrders,searchPublishedStores,type StoreFilters,type StoreOrder } from './store-search';
import {usePublishedStoreRefresh} from './usePublishedStoreRefresh';
import {useMarketplaceFavoriteIds} from './useMarketplaceFavoriteIds';
import type {NearbyOrigin} from './nearby-stores';

type Props={searchMode?:boolean;browsingLocation:BrowsingLocation|null;onBrowsingLocation:(location:BrowsingLocation|null)=>void;page:CustomerPage;session:Session|undefined;api:Client;scope:string|undefined;busy:boolean;commit:Commit;pending:ReviewedCheckout[];journey:Awaited<ReturnType<Client['checkoutJourney']>>;journeyHistory:Awaited<ReturnType<Client['checkoutJourneyHistory']>>;owner:string|undefined;canEditDraft:boolean;canCheckout:boolean;onRetryCheckoutRead:()=>void;draftBook:CartDraftBook;savedAddresses:CustomerAddress[]};
type StoreDetail={store:PublishedStore;offers:Offer[];complete:boolean};
type StoreRead={api:Client;shop:string|undefined;refresh:number;data:PublishedStore[]|StoreDetail|null|'not-found'};
type ServiceAreasRead={api:Client;refresh:number;status:'loading'|'ready'|'error';items:ActiveServiceArea[]};

function measuredCheckoutBody(storeId:number,offer:VariableOffer,measurement:MeasuredQuantity,pickup:MeasuredPickup,requestId:string):ReviewedCheckout{
 return {storeId,requestId,items:[{itemId:offer.itemId,quantity:1,
  expected:{title:offer.title,unit:`${measurement.requestedBase} ${measurement.baseUnit}`,
   priceMinor:measurement.amountMinor,currency:measurement.currency},measuredQuantity:measurement}],
  handoverMethod:'pickup',...(pickup.type==='branch'?{pickupSelection:{branchId:pickup.location.branchId,revision:pickup.location.revision}}:
   {centralPickup:{name:pickup.name,city:pickup.city,address:pickup.address}})};
}

export function Market({searchMode=false,page,api,session,scope,busy,commit,pending,journey,journeyHistory,owner,canEditDraft,canCheckout,onRetryCheckoutRead,draftBook,savedAddresses,browsingLocation,onBrowsingLocation}:Props){
 const formatDate=useProductDateTime();
 const {shop:legacyShop,id,item:sharedItem,campaign:sharedCampaign,cart:cartPage,browse,favorites,location,campaigns:campaignPage,campaignCursor,bannerOffers,bannerCursor,from,gtin,measuredItem,quantity:requestedQuantity}=useGlobalSearchParams<{shop?:string;id?:string;item?:string;campaign?:string;cart?:string;browse?:string;favorites?:string;location?:string;campaigns?:string;campaignCursor?:string;bannerOffers?:string;bannerCursor?:string;from?:string;gtin?:string;measuredItem?:string;quantity?:string}>();
 const shop=id??legacyShop;
 const sharedId=typeof sharedItem==='string'&&/^[1-9][0-9]*$/.test(sharedItem)&&Number.isSafeInteger(Number(sharedItem))?Number(sharedItem):undefined;
 const sharedCampaignId=typeof sharedCampaign==='string'&&/^[1-9][0-9]*$/.test(sharedCampaign)&&Number.isSafeInteger(Number(sharedCampaign))?Number(sharedCampaign):undefined;
 const cursor=campaignCursor&&/^[1-9]\d*$/.test(campaignCursor)&&Number.isSafeInteger(Number(campaignCursor))?Number(campaignCursor):undefined;
 const bannerPageCursor=bannerCursor&&/^[1-9]\d*$/.test(bannerCursor)&&Number.isSafeInteger(Number(bannerCursor))?Number(bannerCursor):undefined;
 const [read,setRead]=useState<StoreRead>();
 const [serviceAreasRead,setServiceAreasRead]=useState<ServiceAreasRead>();
 const [serviceAreasRefresh,setServiceAreasRefresh]=useState(0);
 const [query,setQuery]=useState('');
 const [productSearchOpen,setProductSearchOpen]=useState(false);
 const productSearch=useMarketplaceProductSearch(api);
 const [openedProduct,setOpenedProduct]=useState<{storeId:number;itemId:number}>();
 const [otherFilters,setFilters]=useState<StoreFilters>({});
 const [favoriteScope,setFavoriteScope]=useState<string>();
 const favoriteOnly=!!scope&&!!session&&favoriteScope===scope;
 const favoriteStores=useMarketplaceFavoriteIds(api,session,scope,favoriteOnly&&shop===undefined);
 // A selection belongs to the account that made it.
 useEffect(()=>{setFavoriteScope(value=>value===scope?value:undefined)},[scope]);
 const filters:StoreFilters={...otherFilters,serviceAreaId:browsingLocation?.area?.serviceAreaId,cityId:browsingLocation?.city?.cityId};
 const [openedMarketplaceStore,setOpenedMarketplaceStore]=useState<number>();
 const [storeOrder,setStoreOrder]=useState<StoreOrder>('original');
 const [nearby,setNearby]=useState<NearbyOrigin|null>(null);
 const [nearbyRevision,setNearbyRevision]=useState(0);
 const visibleNearby=nearby&&nearby.scope===scope?nearby:null;
 const visibleOrder=storeOrder==='nearby'&&!visibleNearby?'original':storeOrder;
 useEffect(()=>{setNearby(current=>current?.scope===scope?current:null);
  setStoreOrder(current=>current==='nearby'&&nearby?.scope!==scope?'original':current)},[scope,nearby]);
 const storePageKey=JSON.stringify([query,filters,visibleOrder,favoriteOnly,nearbyRevision]);
 const selectNearby=useCallback((origin:NearbyOrigin|null)=>{
  if(origin&&origin.scope!==scope)return;
  setNearby(origin);setNearbyRevision(n=>n+1);
  setStoreOrder(current=>origin?'nearby':current==='nearby'?'original':current);
 },[scope]);
 const [storePage,setStorePage]=useState({key:storePageKey,page:0});
 useEffect(()=>setStorePage({key:storePageKey,page:0}),[storePageKey]);
 const [refresh,setRefresh]=useState(0);
 const readBanners=useCallback(async()=>({items:shop===undefined?await api.publishedBanners():[] as MerchandisingBanner[]}),[api,shop]);
 const bannerFeed=usePublicContentPage(readBanners,refresh);
 const banners=bannerFeed.state==='ready'?bannerFeed.page.items:[];
 const campaigns=useFeaturedCampaigns(api,refresh);
 const [discard,setDiscard]=useState<{owner:string|undefined;id:number}>();
 const [reviewFlow,setReviewFlow]=useState<BasketReviewFlow>();
 const [recentReceipt,setRecentReceipt]=useState<{scope:string;id:number}>();
 const confirmed=recentReceipt?.scope===scope?recentReceipt:undefined;
 const [historyView,setHistoryView]=useState<{scope:string|undefined;open:boolean;count:number}>({scope,open:false,count:5});
 const historyOpen=historyView.scope===scope&&historyView.open;
 const historyCount=historyView.scope===scope?historyView.count:5;
 const [olderHistoryState,setOlderHistoryState]=useState<{owner:string|undefined;cursor?:string;exhausted?:boolean;items:Props['journeyHistory']}>({owner,items:[]});
 const historyCursor=journeyHistory.at(-1)?.journeyId;
 const olderPage=scope&&olderHistoryState.owner===scope&&olderHistoryState.cursor===historyCursor?olderHistoryState:undefined;
 const olderHistory=olderPage?.items??[];
 const previousJourneys=[...journeyHistory,...olderHistory].filter(item=>item.journeyId!==journey?.journeyId);
 const scopedRead=read?.shop===shop&&read?.api===api?read:undefined;
 const data=scopedRead?.refresh===refresh?scopedRead.data:undefined;
 const acceptStore=useCallback((store:PublishedStore)=>{
  setRead(value=>{
   if(value?.api!==api||value.shop!==shop||value.refresh!==refresh||!value.data||typeof value.data!=='object'||Array.isArray(value.data)||value.data.store.id!==store.id)return value;
   return {...value,data:{...value.data,store}};
  });
 },[api,shop,refresh]);
 const failStore=useCallback((notFound:boolean)=>{
  setRead(value=>value?.api===api&&value.shop===shop&&value.refresh===refresh?
   {...value,data:notFound?'not-found':null}:value);
 },[api,shop,refresh]);
 const checkingStore=usePublishedStoreRefresh(api,shop,refresh,
  !!data&&typeof data==='object'&&!Array.isArray(data),acceptStore,failStore);
 // Keep the same Store mounted during its refresh so the draft isn't reset.
 // This snapshot can never authorize checkout and is discarded on failure.
 const displayed=data===undefined?scopedRead?.data:data;
 const stores=Array.isArray(displayed)?displayed:undefined;
 const detail=displayed&&typeof displayed==='object'&&!Array.isArray(displayed)?displayed:undefined;
 const unavailable=data==='not-found';
 const error=data===null||unavailable;
 const {drafts,memoryOnly,sync,edit}=draftBook;
 const draftReady=canEditDraft&&drafts.owner===owner;
 const storesForScope=visibleDrafts(drafts,owner,draftReady);
 const storeId=detail?.store.id;
 const cart:Cart=storeId!==undefined&&String(storeId)===shop?storesForScope[storeId]??{}:{};
 useEffect(()=>sync(owner,canEditDraft),[owner,canEditDraft,sync]);
 useEffect(()=>{
  setReviewFlow(value=>value?.owner===owner?value:undefined);
  setRecentReceipt(value=>value?.scope===owner?value:undefined);
 },[owner]);
 function updateCart(id:number,update:(current:Cart)=>Cart){
  return draftReady&&edit(owner,id,update);
 }
 const [recoveryView,setRecoveryView]=useState<{scope:string;requestId:string|null}>();
 const [measuredRecovery,setMeasuredRecovery]=useState<{scope:string;body:ReviewedCheckout}>();
 const activeAttempts=scope?pending:[];
 const recovery=recoveryView?.scope===scope?recoveryView:undefined;
 // A saved attempt owns its Store, not the rest of the Customer workspace.
 const savedRetry=shop!==undefined?activeAttempts.find(attempt=>String(attempt.storeId)===shop):
  page!=='market'?undefined:recovery?activeAttempts.find(attempt=>attempt.requestId===recovery.requestId):activeAttempts[0];
 const localRetry=shop===undefined&&page==='market'&&measuredRecovery?.scope===scope&&
  recovery?.requestId===measuredRecovery?.body.requestId?measuredRecovery?.body:undefined;
 const retry=savedRetry??localRetry;
 const localOnly=!!localRetry&&!savedRetry;
 function showRecovery(requestId:string|null){
  if(!scope||!canCheckout)return;
  setCloseConfirmation(undefined);
  setRecoveryView({scope,requestId});router.replace('/');
 }
 // biome-ignore lint/correctness/useExhaustiveDependencies: the owner is the boundary of recovery navigation.
 useEffect(()=>{setRecoveryView(undefined);setMeasuredRecovery(undefined)},[owner]);
 const [closeConfirmation,setCloseConfirmation]=useState<{scope:string;requestId:string}>();
 const confirmClose=!!scope&&!!retry&&closeConfirmation?.scope===scope&&closeConfirmation.requestId===retry.requestId;
 const [blockedReview,setBlockedReview]=useState<{scope:string;requestId:string}>();
 const recoveryBlocked=blockedReview?.scope===scope&&blockedReview?.requestId===retry?.requestId;
 // biome-ignore lint/correctness/useExhaustiveDependencies: changing account or checkout revokes a previous close confirmation.
 useEffect(()=>setCloseConfirmation(undefined),[scope,retry?.requestId]);
 // A failed write temporarily clears verified order rows. Preserve the
 // in-memory recovery decision through that refresh, never across owners.
 // biome-ignore lint/correctness/useExhaustiveDependencies: the owner is the boundary of this in-memory recovery state.
 useEffect(()=>setBlockedReview(undefined),[owner]);
 useEffect(()=>{
  let active=true;
  setRead(current=>current?.api===api&&current.shop===shop?current:undefined);
  function show(data:StoreRead['data']){
   if(active)setRead({api,shop,refresh,data});
  }
  async function load(){
   if(shop===undefined)return api.marketplace();
   if(typeof shop!=='string'||!/^[1-9][0-9]*$/.test(shop))throw new Error();
   const result=await api.shop(Number(shop),true);
   return {...result,complete:result.offers.length<24};
  }
  void load().then(show,error=>show(error instanceof ServiceError&&error.status===404&&shop!==undefined?'not-found':null));
  return ()=>{active=false};
 },[api,shop,refresh]);
 const areaAttempt=refresh+serviceAreasRefresh;
 useEffect(()=>{
  if(shop!==undefined)return;
  let active=true;
  setServiceAreasRead(current=>current?.api===api&&current.refresh===areaAttempt?current:{api,refresh:areaAttempt,status:'loading',items:[]});
  void api.listActiveServiceAreas().then(
   areas=>{if(active)setServiceAreasRead({api,refresh:areaAttempt,status:'ready',items:areas})},
   ()=>{if(active)setServiceAreasRead({api,refresh:areaAttempt,status:'error',items:[]})}
  );
  return ()=>{active=false};
 },[api,shop,areaAttempt]);
 const scopedServiceAreas=serviceAreasRead?.api===api&&serviceAreasRead.refresh===areaAttempt?serviceAreasRead:undefined;
 const serviceAreas=scopedServiceAreas?.status==='ready'?scopedServiceAreas.items:[];
 const serviceAreasState=scopedServiceAreas?.status??'loading';
 function changeFilters(next:StoreFilters){
  setFilters({...next,serviceAreaId:undefined,cityId:undefined});
  if(next.serviceAreaId!==undefined){
   if(next.serviceAreaId===browsingLocation?.area?.serviceAreaId)return;
   const area=serviceAreas.find(item=>item.serviceAreaId===next.serviceAreaId);
   if(area)onBrowsingLocation({area});
   return;
  }
  if(next.cityId!==undefined){
   if(next.cityId===browsingLocation?.city?.cityId)return;
   const city=serviceCities(serviceAreas).find(item=>item.cityId===next.cityId);
   if(city)onBrowsingLocation({city});
   return;
  }
  if(browsingLocation)onBrowsingLocation(null);
 }
 function resumeJourney(selected:Props['journey']){
  if(!scope||!selected)return;
  showRecovery(null);
  setReviewFlow({owner:scope,journeyId:selected.journeyId,outcomes:selected.stores.flatMap(store=>
   store.state==='recorded'&&typeof store.orderId==='number'?[{storeId:store.storeId,orderId:store.orderId}]:[])});
 }
 async function finishCheckout(client:Client,session:Session,reviewed:ReviewedCheckout,orderId:number,closeAttempt=true,recovered=false){
  if(!scope)return `تم تسجيل الطلب رقم ${orderId}. راجع طلباتك.`;
  setMeasuredRecovery(undefined);
  confirmationFeedback();
  setRecentReceipt({scope,id:orderId});
  setReviewFlow(current=>recovered
   ?recordRecoveredReviewOutcome(current,scope,reviewed.requestId,reviewed.storeId,orderId,
     [...(journey?[journey]:[]),...previousJourneys])
   :recordReviewOutcome(current,scope,reviewed.storeId,orderId));
  let changedCart=false;
  const retiredCart=updateCart(reviewed.storeId,current=>{
   if(reviewed.items.some(item=>item.measuredQuantity))return current;
   const next=retireReviewedCart(current,reviewed.items);
   changedCart=next===current&&Object.keys(current).length>0;
   return next;
  });
  router.replace('/');setRefresh(n=>n+1);
  const confirmed=`تم تسجيل الطلب رقم ${orderId} • راجع تفاصيله في طلباتي.`;
  if(!retiredCart)return `${confirmed} لم يتأكد حذف مسودة السلة من هذا الجهاز؛ أبقينا محاولة الاسترجاع.`;
  if(closeAttempt){
   try { await client.closeCheckoutAttempt(session,reviewed.requestId); }
   catch { return `${confirmed} إذا بقيت المحاولة المحفوظة، استعلم عن نتيجتها قبل المتابعة.`; }
  }
  return changedCart?`${confirmed} أبقينا السلة المعدّلة؛ راجعها قبل أي طلب جديد.`:confirmed;
 }
 function reserve(body:ReviewedCheckout,reconcile=false){
  if(!scope||!canCheckout)return;
  commit(async(client,session)=>{
   // Persist before sending a reservation. No automatic write on restart.
   const journeyId=reviewFlow?.owner===scope&&reviewFlow.selectedStore===body.storeId?reviewFlow.journeyId:undefined;
   const reviewed=reconcile?body:await client.saveCheckoutAttempt(session,body,journeyId);
   const existing=reconcile?await client.checkoutReceipt(session,reviewed):null;
   let saved=existing;
   if(!saved){
    try { saved=await client.checkout(session,reviewed); }
    catch(error){
     if(reconcile&&error instanceof ServiceError&&error.status===409){
      setBlockedReview({scope,requestId:reviewed.requestId});
     }
     throw error;
    }
   }
   return finishCheckout(client,session,reviewed,saved.id,true,reconcile);
  },'تعذّر تأكيد الحجز. راجع المحاولة المحفوظة والعرض قبل المتابعة.');
 }
 // Opening the cart tab starts from the cart overview.
 // biome-ignore lint/correctness/useExhaustiveDependencies: navigation to the cart clears the transient review view.
 useEffect(()=>{if(cartPage==='1')setReviewFlow(undefined)},[cartPage]);
 const receiptLink=confirmed?<Button variant="ghost" disabled={busy} onPress={()=>openOrderReceipt(confirmed.id)}>عرض إيصال الطلب رقم {confirmed.id}</Button>:null;
 const [extra,setExtra]=useState<{api:Client;shop:string;refresh:number;offers:Offer[]}>();
 const extras=extra?.api===api&&extra.shop===shop&&extra.refresh===refresh?extra.offers:[];
 const offers=[...(detail?.offers??[]),...extras.filter(item=>!detail?.offers.some(row=>row.id===item.id))];
 const review=reviewCart(cart,offers);
 const allFlight=useRef<{api:Client;shop:string;refresh:number;promise:Promise<boolean>}|undefined>(undefined);
 const requestAll=useCallback(()=>{
  if(!shop)return Promise.resolve(false);
  const current=allFlight.current;
  if(current?.api===api&&current.shop===shop&&current.refresh===refresh)return current.promise;
  const promise=api.shop(Number(shop)).then(result=>{
   setRead(value=>value?.api===api&&value.shop===shop&&value.refresh===refresh?
    {...value,data:{...result,complete:true}}:value);
   return true;
  },()=>false).finally(()=>{if(allFlight.current?.promise===promise)allFlight.current=undefined});
  allFlight.current={api,shop,refresh,promise};return promise;
 },[api,shop,refresh]);
 const lookupKey=detail&&!detail.complete?Object.values(cart)
  .map(line=>line.itemId).filter(id=>!detail.offers.some(item=>item.id===id)).sort((a,b)=>a-b).join(','):'';
 const [lookupAttempt,setLookupAttempt]=useState(0);
 const [lookup,setLookup]=useState<{api:Client;shop:string;refresh:number;key:string;attempt:number;ok:boolean}>();
 const lookupResult=lookup?.api===api&&lookup.shop===shop&&lookup.refresh===refresh&&lookup.key===lookupKey&&lookup.attempt===lookupAttempt?lookup:undefined;
 const missingCart=!!lookupKey&&!lookupResult?.ok;
 const failedLookup=!!lookupResult&&!lookupResult.ok;
 useEffect(()=>{
  if(!shop||!lookupKey)return;
  let active=true;
  setLookup(undefined);
  const ids=lookupKey.split(',').map(Number);
  const batches=Array.from({length:Math.ceil(ids.length/50)},(_,i)=>ids.slice(i*50,i*50+50));
  void Promise.all(batches.map(batch=>api.catalogueLookup(Number(shop),batch))).then(groups=>{
   if(!active)return;
   const wanted=new Set(ids),rows=groups.flat();
   setExtra(previous=>{
    const old=previous?.api===api&&previous.shop===shop&&previous.refresh===refresh?previous.offers:[];
    return {api,shop,refresh,offers:[...old.filter(item=>!wanted.has(item.id)),...rows]};
   });
   setLookup({api,shop,refresh,key:lookupKey,attempt:lookupAttempt,ok:true});
  },()=>{if(active)setLookup({api,shop,refresh,key:lookupKey,attempt:lookupAttempt,ok:false})});
  return ()=>{active=false};
 },[api,shop,refresh,lookupKey,lookupAttempt]);
 function remember(item:Offer){
  if(!shop||item.storeId!==Number(shop))return;
  setRead(value=>{
   if(value?.api!==api||value.shop!==shop||value.refresh!==refresh||!value.data||
    typeof value.data!=='object'||Array.isArray(value.data))return value;
   return {...value,data:{...value.data,offers:value.data.offers.map(row=>row.id===item.id?item:row)}};
  });
  setExtra(previous=>{
   const rows=previous?.api===api&&previous.shop===shop&&previous.refresh===refresh?previous.offers:[];
   return {api,shop,refresh,offers:[...rows.filter(row=>row.id!==item.id),item]};
  });
 }
 async function nextCataloguePage(){
  if(!shop||!detail||detail.complete)return false;
  const after=detail.offers.at(-1)?.id??0;
  try{
   const rows=await api.cataloguePage(Number(shop),after);
   setRead(value=>{
    if(value?.api!==api||value.shop!==shop||value.refresh!==refresh||!value.data||typeof value.data!=='object'||Array.isArray(value.data)||value.data.complete)return value;
    if(value.data.offers.at(-1)?.id!==after)return value;
    return {...value,data:{...value.data,offers:[...value.data.offers,...rows],complete:rows.length<24}};
   });
   return true;
  }catch{return false}
 }
 if(retry)return <Stack gap="md" padding="lg" radius="card" background="surface">
  <ItemTitle>محاولة شراء محفوظة</ItemTitle>
  {receiptLink}
  <Body>المتجر رقم {retry.storeId}. سنستعلم عن النتيجة قبل إعادة الحجز.</Body>
  {localOnly?<Body color="warning" role="status">لم تظهر المحاولة في قائمة الخادم بعد. يمكنك إعادة تأكيد المراجعة بالمرجع نفسه.</Body>:null}
  {activeAttempts.filter(attempt=>attempt.requestId!==retry.requestId).map(attempt=>
   <Button key={attempt.requestId} disabled={busy} onPress={()=>showRecovery(attempt.requestId)}>محاولة المتجر رقم {attempt.storeId}</Button>)}
  <Button disabled={busy} onPress={()=>showRecovery(null)}>متابعة التسوق في متاجر أخرى</Button>
  {journey?<Button disabled={busy} onPress={()=>resumeJourney(journey)}>استعادة نتائج مراجعة السلال</Button>:null}
  {retry.items.map(i=><Stack key={i.itemId} gap="xs">
   <Body emphasis="strong">{i.expected.title}</Body>
   <Body>{i.measuredQuantity?`${i.measuredQuantity.requestedBase} ${i.measuredQuantity.baseUnit}`:`${i.quantity} ${i.expected.unit}`} · {formatMoney(i.expected.priceMinor,i.expected.currency)}</Body>
  </Stack>)}
  <Body>الإجمالي {formatMoney(retry.items.reduce((sum,i)=>sum+BigInt(i.quantity)*BigInt(i.expected.priceMinor),0n),retry.items[0]!.expected.currency)}</Body>
  {retry.handoverMethod==='delivery'?<Body>جهة التوصيل: {retry.deliverySource==='bthwani'?'كابتن بثواني':'كابتن المتجر'}</Body>:null}
  {retry.handoverMethod==='delivery'&&stores?.some(s=>s.id===retry.storeId&&((retry.deliverySource==='store'&&!s.storeDeliveryEnabled)||(retry.deliverySource==='bthwani'&&!s.platformDeliveryEnabled)))?<Body color="warning" role="alert">جهة التوصيل المختارة غير متاحة حاليًا في المتجر. يمكنك الاستعلام عن طلب سابق أو إنهاء المحاولة.</Body>:null}
  {retry.handoverMethod==='delivery'&&retry.deliveryDestination?<Body>توصيل: {retry.deliveryDestination.recipientName} · {retry.deliveryDestination.address}</Body>:
   retry.handoverMethod==='pickup'?<RecoveryPickup api={api} storeId={retry.storeId} selection={retry.pickupSelection} central={retry.centralPickup}/>:null}
  {recoveryBlocked?<Body color="warning" role="alert">لا يمكن متابعة الحجز بهذه المراجعة. يمكنك إنهاء المحاولة ثم مراجعة طلب جديد.</Body>:
   <Button variant="primary" disabled={busy} onPress={()=>reserve(retry,!localOnly)}>متابعة الحجز السابق</Button>}
  {confirmClose?<Stack gap="sm">
   <Body>إنهاء المحاولة يمنع إنشاء طلب جديد منها، ولا يلغي أي طلب مسجل.</Body>
   <Button disabled={busy} onPress={()=>commit(async(client,session)=>{
    if(localOnly)await client.saveCheckoutAttempt(session,retry);
    try{await client.closeCheckoutAttempt(session,retry.requestId)}
    catch(error){
     if(error instanceof ServiceError&&error.status<500)throw error;
     // A lost reply may have closed the attempt. Read the owner's active
     // attempts before deciding whether to inspect the order receipt.
     const attempts=await client.listCheckoutAttempts(session);
     if(attempts.some(attempt=>attempt.requestId===retry.requestId))throw error;
    }
    // Closure and order creation share the server's account lock. Read after
    // closure to include a checkout that committed while this action waited.
    let receipt:Awaited<ReturnType<Client['checkoutReceipt']>>;
    try { receipt=await client.checkoutReceipt(session,retry); }
    catch {
     setCloseConfirmation(undefined);setRefresh(n=>n+1);router.replace('/');
     return 'أُنهِيت المحاولة، وتعذّر التحقق من الطلب. راجع طلباتك قبل شراء السلة مجددًا.';
    }
    if(receipt)return finishCheckout(client,session,retry,receipt.id,false,true);
    setMeasuredRecovery(undefined);setCloseConfirmation(undefined);setRefresh(n=>n+1);router.replace('/');
    return 'تم إنهاء المحاولة. راجع طلباتك.';
   },'لم يتأكد إنهاء المحاولة. راجع الحالة المحدّثة.')}>تأكيد إنهاء المحاولة</Button>
   <Button disabled={busy} onPress={()=>setCloseConfirmation(undefined)}>رجوع</Button>
  </Stack>:<Button disabled={busy} onPress={()=>{if(scope)setCloseConfirmation({scope,requestId:retry.requestId})}}>إنهاء المحاولة السابقة</Button>}
 </Stack>;
 function change(item:Offer,delta:number){
  if(storeId===undefined)return;
  remember(item);
  updateCart(storeId,prev=>{
   const qty=prev[item.id]?draftQuantity(prev[item.id]!):0;
   if(qty===null)return prev;
   const next=qty+delta;
   if(next<0||next>10000||(delta>0&&next>item.stockQty))return prev;
   return editLine(prev,item,String(next));
  });
 }
 const foundStores=stores&&searchPublishedStores(stores,query,filters);
 const matches=foundStores&&(favoriteOnly?foundStores.filter(store=>favoriteStores.ids?.has(store.id)):foundStores);
 const loading=data===undefined;
 const unavailableId=unavailable?Number(shop):0;
 const canDiscard=draftReady&&unavailableId>0&&Object.keys(storesForScope[unavailableId]??{}).length>0;
 const confirmDiscard=discard?.id===unavailableId&&discard.owner===owner;
 const currentReview=scope&&draftReady&&reviewFlow?.owner===scope?reviewFlow:undefined;
 function openCanonicalStore(id:number){setDiscard(undefined);router.replace({pathname:'/store/[id]',params:{id:String(id)}})}
 function openStore(id:number,gtin?:string,quantity?:number){setReviewFlow(undefined);if(gtin){setDiscard(undefined);router.replace({pathname:'/store/[id]',params:{id:String(id),gtin,...(quantity!==undefined&&Number.isSafeInteger(quantity)&&quantity>=1&&quantity<=10000?{quantity:String(quantity)}:{})}})}else openCanonicalStore(id)}
 function openMarketplaceStore(id:number){
  setDiscard(undefined);setReviewFlow(undefined);setOpenedMarketplaceStore(id);
  router.push({pathname:'/store/[id]',params:{id:String(id),from:'marketplace'}});
 }
 function openCampaign(storeId:number,campaignId:number){
  setDiscard(undefined);setReviewFlow(undefined);setOpenedMarketplaceStore(storeId);
  router.push({pathname:'/store/[id]',params:{id:String(storeId),campaign:String(campaignId),from:'marketplace'}});
 }
 function openProduct(storeId:number,itemId:number){
  setDiscard(undefined);setReviewFlow(undefined);
  setOpenedProduct({storeId,itemId});
  router.push({pathname:'/store/[id]',params:{id:String(storeId),item:String(itemId),from:'product-search'}});
 }
 const fromProductSearch=from==='product-search'&&productSearchOpen&&openedProduct?.storeId===Number(shop)&&openedProduct.itemId===sharedId;
 function returnToDiscovery(){
  if(fromProductSearch&&router.canGoBack())router.back();
  else if(from==='marketplace'&&openedMarketplaceStore===Number(shop)&&router.canGoBack())router.back();
  else if(from==='saved-carts')router.canGoBack()?router.back():router.replace({pathname:'/',params:{cart:'1'}});
  else if(from==='marketplace')router.replace({pathname:'/',params:{browse:'1'}});
  else if(from==='banner-offers')router.replace({pathname:'/',params:{bannerOffers:'1',...(bannerPageCursor?{bannerCursor:String(bannerPageCursor)}:{})}});
  else if(from==='campaigns')router.replace({pathname:'/',params:{campaigns:'1',...(cursor?{campaignCursor:String(cursor)}:{})}});
  else router.replace('/');
 }
 const storeBackLabel=from==='saved-carts'?'العودة إلى سلاتي':fromProductSearch?'العودة إلى نتائج المنتجات':from==='marketplace'?'العودة إلى المتاجر':from==='banner-offers'?'العودة إلى اللافتات':from==='campaigns'?'العودة إلى العروض':currentReview?'العودة إلى مراجعة السلال':'كل المتاجر';
 function continueReview(id:number){
  setReviewFlow(value=>value&&value.owner===scope?{...value,selectedStore:id}:value);
  openCanonicalStore(id);
 }
 const selectedJourney=currentReview&&journey?.journeyId===currentReview.journeyId?journey:
  previousJourneys.find(item=>item.journeyId===currentReview?.journeyId);
 if(shop===undefined&&bannerOffers==='1')return <PublicBannerBrowser api={api} cursor={bannerPageCursor} onOpen={storeId=>
  router.replace({pathname:'/store/[id]',params:{id:String(storeId),from:'banner-offers',...(bannerPageCursor?{bannerCursor:String(bannerPageCursor)}:{})}})}/>;
 if(shop===undefined&&campaignPage==='1')return <PublicCampaignBrowser api={api} cursor={cursor} onOpen={(storeId,campaignId)=>router.push({pathname:'/store/[id]',params:{id:String(storeId),campaign:String(campaignId),from:'campaigns',...(cursor?{campaignCursor:String(cursor)}:{})}})}/>;
 if(shop===undefined&&favorites==='1')return <Stack gap="lg">
  {from==='more'?<Button variant="ghost" onPress={()=>router.replace({pathname:'/',params:{account:'1'}})}>العودة إلى إدارة الحساب</Button>:null}
  <ItemTitle>المفضلة</ItemTitle>
  {scope&&session?<><FavoriteStores key={scope} client={api} session={session} onOpen={openStore} initialOpen/>
   <FavoriteOffers key={`${scope}:offers`} client={api} session={session} onOpen={openProduct}/></>:
   <Stack background="surface" padding="lg" radius="card" gap="sm">
    <Body color="muted">سجّل الدخول لعرض متاجرك المفضلة.</Body>
    <Button variant="primary" onPress={()=>router.replace({pathname:'/',params:{account:'1'}})}>تسجيل الدخول</Button>
   </Stack>}
 </Stack>;
 if(shop===undefined&&cartPage==='1'&&!currentReview)return <Stack gap="lg">
  {from==='orders'?<CustomerOrderTabs active="carts" disabled={busy}/>:null}
  <Stack gap="xs">
   <ItemTitle>سلتي</ItemTitle>
   <Body color="muted">راجع سلال المتاجر وافتح كل متجر لتعديل أصنافه.</Body>
  </Stack>
  {Object.values(storesForScope).some(c=>Object.keys(c).length>0)?
   <BasketReview carts={storesForScope} shop={api.shop} busy={busy} onOpen={id=>{
     setReviewFlow(undefined);router.push({pathname:'/store/[id]',params:{id:String(id),from:'saved-carts'}});
    }}
    onClose={()=>router.replace(from==='orders'?{pathname:'/',params:{orders:'1'}}:'/')} closeLabel={from==='orders'?'العودة إلى طلباتي':undefined} outcomes={[]} stores={stores??[]}/>:
   <Stack background="surface" radius="card" padding="lg" gap="sm">
    <Body color="muted">سلتك فارغة حالياً.</Body>
    <Button variant="primary" onPress={()=>router.replace('/')}>تصفح المتاجر</Button>
    {from==='orders'?<Button variant="ghost" onPress={()=>router.replace({pathname:'/',params:{orders:'1'}})}>العودة إلى طلباتي</Button>:null}
   </Stack>}
  {scope&&draftReady&&Object.values(storesForScope).some(c=>Object.keys(c).length>0)?
   <Button variant="primary" disabled={busy||!canCheckout} onPress={()=>{setReviewFlow({owner:scope,journeyId:uuid.v4(),outcomes:[]});router.replace('/')}}>مراجعة سلال المتاجر</Button>:null}
  {journey&&scope?<Button disabled={busy} onPress={()=>resumeJourney(journey)}>استعادة نتائج مراجعة السلال</Button>:null}
  {activeAttempts.length>0?<Button disabled={busy} onPress={()=>showRecovery(activeAttempts[0]!.requestId)}>
   المحاولات المحفوظة ({activeAttempts.length})
  </Button>:null}
  {scope&&previousJourneys.length>0?<Stack gap="md" background="surface" padding="lg" radius="card" borderWidth={1} borderColor="border">
   <Row alignItems="center" gap="sm">
    <Stack flex={1} gap="xs">
     <ItemTitle>مراجعات السلال السابقة</ItemTitle>
     <Body color="muted">استعرض نتائج المراجعات المحفوظة واستعدها عند الحاجة.</Body>
    </Stack>
    <Button compact variant="tonal" expanded={historyOpen}
     onPress={()=>setHistoryView({scope,open:!historyOpen,count:5})}>{historyOpen?'إخفاء السجل':'عرض السجل'}</Button>
   </Row>
   {historyOpen?<>
    {previousJourneys.slice(0,historyCount).map(item=>{
     const recorded=item.stores.filter(store=>store.state==='recorded').length;
     const pendingCount=item.stores.filter(store=>store.state==='pending').length;
     const closed=item.stores.filter(store=>store.state==='closed').length;
     return <Row key={item.journeyId} testID={`journey-history-${item.journeyId}`} alignItems="center" gap="sm"
      borderTopWidth={1} borderColor="border" padding="sm">
      <Stack flex={1} gap="xs">
       <Body emphasis="strong">{formatDate(item.createdAt)}</Body>
       <Body color="muted">{recorded} طلبات مسجلة · {pendingCount} قيد المتابعة · {closed} منتهية</Body>
       <Body color="muted">#{item.journeyId.slice(0,8)}</Body>
      </Stack>
      <Button compact variant="ghost" disabled={busy||!canCheckout} onPress={()=>resumeJourney(item)}>عرض المراجعة</Button>
     </Row>;
    })}
    {historyCount<previousJourneys.length?<Button compact variant="secondary"
     onPress={()=>setHistoryView({scope,open:true,count:historyCount+5})}>عرض المزيد من السجل</Button>:null}
    {historyCount>=previousJourneys.length&&journeyHistory.length===20&&!olderPage?.exhausted?<Button compact disabled={busy||!canCheckout} onPress={()=>commit(async(client,session)=>{
     const before=olderHistory.at(-1)?.journeyId??historyCursor;
     if(!before)return 'لا توجد مراجعات أقدم.';
     const page=await client.checkoutJourneyHistory(session,before);
     setOlderHistoryState({owner:scope,cursor:historyCursor,items:[...olderHistory,...page],exhausted:page.length<20});
     setHistoryView({scope,open:true,count:historyCount+5});
     return page.length?'تم تحميل مراجعات أقدم.':'لا توجد مراجعات أقدم.';
    },'تعذر تحميل مراجعات أقدم.')}>تحميل مراجعات أقدم</Button>:null}
   </>:null}
  </Stack>:null}

 </Stack>;
 if(shop===undefined&&currentReview)return <Stack gap="md">
  {selectedJourney?<Stack gap="sm" padding="md" radius="card" background="surface">
   <ItemTitle>حالة متاجر هذه المراجعة</ItemTitle>
   {selectedJourney.stores.map(store=><Stack key={store.requestId} testID={`checkout-journey-${store.requestId}`} gap="xs">
    <Body>المتجر رقم {store.storeId}: {store.state==='recorded'?'طلب مسجّل':store.state==='closed'?'أُنهيت المحاولة دون طلب':'محاولة محفوظة بانتظار المتابعة'}</Body>
    {store.state==='pending'?<Button disabled={busy} onPress={()=>showRecovery(store.requestId)}>عرض المحاولة المحفوظة</Button>:null}
   </Stack>)}
  </Stack>:null}
  <BasketReview key={currentReview.owner} carts={storesForScope}
   shop={api.shop} busy={busy} onOpen={continueReview} onClose={()=>setReviewFlow(undefined)}
   outcomes={currentReview.outcomes} stores={stores??[]}/>
 </Stack>;


 return <Stack gap="lg">
  {shop!==undefined?<StoreMetadata store={data&&typeof data==='object'&&!Array.isArray(data)?data.store:undefined}/>:null}
  {shop===undefined?receiptLink:null}
  {memoryOnly&&owner?<Body role="status" color="warning">حفظ السلة غير متاح. تبقى التعديلات الحالية في هذه الجلسة فقط.</Body>:null}
  {shop!==undefined&&(!detail||String(detail.store.id)!==shop)?<Row gap="sm" flexWrap="wrap">
   <Button variant="ghost" disabled={busy} onPress={returnToDiscovery}>{storeBackLabel}</Button>
   <Button variant="ghost" disabled={busy||loading} onPress={()=>setRefresh(n=>n+1)}>
    {error?'إعادة المحاولة':shop===undefined?'تحديث المتاجر':'تحديث المتجر والعروض'}
   </Button>
  </Row>:null}
  {!canCheckout?<Stack gap="xs">
   <Body role="alert" color="warning">تعذرت قراءة محاولات الشراء. أعد تحديث الحساب قبل متابعة الحجز.</Body>
   <Button variant="secondary" disabled={busy} onPress={onRetryCheckoutRead}>إعادة قراءة محاولات الشراء</Button>
  </Stack>:null}
  {error?<Stack background="warningSurface" radius="card" padding="lg" gap="sm">
    <Body color="warning" role="alert">{shop===undefined?'تعذّر عرض المتاجر.':unavailable?'هذا المتجر غير متاح حاليًا.':'تعذّر عرض المتجر.'}</Body>
    {shop===undefined?<Button variant="ghost" disabled={busy||loading} onPress={()=>setRefresh(n=>n+1)}>إعادة المحاولة</Button>:null}
    {canDiscard&&(confirmDiscard?<Stack gap="sm">
     <Body>يؤثر إفراغ السلة على هذا المتجر فقط. لا يغيّر أي طلب مسجّل.</Body>
     <Button variant="danger" disabled={busy} onPress={()=>{updateCart(unavailableId,()=>({}));setDiscard(undefined)}}>تأكيد إفراغ السلة</Button>
     <Button disabled={busy} onPress={()=>setDiscard(undefined)}>تراجع</Button>
    </Stack>:<Button variant="ghost" disabled={busy} onPress={()=>setDiscard({owner,id:unavailableId})}>إفراغ سلة المتجر غير المتاح</Button>)}
   </Stack>:
   shop===undefined&&matches?<MarketplaceResults searchMode={searchMode} api={api} session={session} scope={scope} filtersOpen={location==='1'} onToggleFilters={()=>router.setParams({location:location==='1'?'0':'1'})} browseOnly={browse==='1'} onRefresh={()=>setRefresh(n=>n+1)} refreshing={loading} allStores={stores??[]} stores={matches} serviceAreas={serviceAreas} serviceAreasState={serviceAreasState} onRetryServiceAreas={()=>setServiceAreasRefresh(n=>n+1)} campaigns={campaigns} banners={banners} carts={storesForScope} query={query} busy={busy}
    filters={filters} onFilters={changeFilters} favoriteOnly={favoriteOnly} favoriteStatus={favoriteStores.status}
    onFavoriteOnly={value=>setFavoriteScope(value?scope:undefined)} onFavoriteRefresh={favoriteStores.refresh}
    onClearFilters={()=>{changeFilters({});setFavoriteScope(undefined)}} onQuery={setQuery} onOpen={openStore} onOpenCard={openMarketplaceStore} onOpenCampaign={openCampaign} productSearch={productSearch}
    order={visibleOrder} onOrder={setStoreOrder} nearby={visibleNearby} onNearby={selectNearby} requestedPage={storePage.key===storePageKey?storePage.page:0}
    onPage={page=>setStorePage({key:storePageKey,page})}
    productSearchOpen={productSearchOpen} setProductSearchOpen={setProductSearchOpen} onOpenProduct={openProduct}/>:
   detail&&String(detail.store.id)===shop?<Stack gap="md">
    {loading?<Body role="status" color="muted">جارٍ تحديث المتجر والعروض. انتظر قبل تأكيد الطلب.</Body>:
     checkingStore?<Body role="status" color="muted">جارٍ التحقق من حالة المتجر. انتظر قبل تأكيد الطلب.</Body>:null}
    {missingCart&&failedLookup?<Stack gap="sm"><Body role="alert">تعذر تحديث منتجات السلة.</Body><Button onPress={()=>{setLookup(undefined);setLookupAttempt(n=>n+1)}}>إعادة تحديث السلة</Button></Stack>:null}
    <StoreExperience onBack={returnToDiscovery} backLabel={storeBackLabel} onRefresh={()=>setRefresh(n=>n+1)} refreshDisabled={busy||loading} onRefreshSavedAddresses={onRetryCheckoutRead} sharedId={sharedId} sharedCampaignId={sharedCampaignId} initialMeasuredItem={measuredItem&&/^[1-9][0-9]*$/.test(measuredItem)&&Number.isSafeInteger(Number(measuredItem))?Number(measuredItem):undefined} initialQuantity={gtin&&/^[0-9]{14}$/.test(gtin)&&requestedQuantity&&/^[1-9][0-9]{0,4}$/.test(requestedQuantity)&&Number(requestedQuantity)<=10000?Number(requestedQuantity):undefined} initialQuery={gtin&&/^[0-9]{14}$/.test(gtin)?gtin:undefined} api={api} session={session} scope={scope} key={`${String(owner??'guest')}:${detail.store.id}:${sharedId??''}:${sharedCampaignId??''}:${gtin??''}:${requestedQuantity??''}:${measuredItem??''}`} ratingControl={<StoreRatingSummary compact client={api} id={detail.store.id}/>} favoriteControl={<FavoriteButton compact key={`${scope??'guest'}:${detail.store.id}`} client={api} session={session} id={detail.store.id} onSignIn={()=>router.push({pathname:'/',params:{account:'1'}})}/> } store={detail.store} offers={detail.offers} cartOffers={offers} complete={detail.complete} onNextPage={nextCataloguePage} onRequestAll={requestAll} cart={cart} review={review}
    busy={busy||loading||missingCart||checkingStore} locked={!draftReady||missingCart} canCheckout={canCheckout} signedIn={!!scope} savedAddresses={savedAddresses} onChange={change}
    onAddBundle={bundle=>{
     if(!draftReady||!canCheckout||missingCart||busy)return false;
     const next=addBundleToCart(cart,bundle);
     if(!next)return false;
     for(const c of bundle.components)remember(c.offer);
     updateCart(detail.store.id,prev=>addBundleToCart(prev,bundle)??prev);
     return true;
    }}
    onEdit={(item,raw)=>{remember(item);updateCart(detail.store.id,prev=>editLine(prev,item,raw))}}
    onReview={item=>{remember(item);updateCart(detail.store.id,prev=>reviewLine(prev,item))}}
    onRemove={id=>updateCart(detail.store.id,prev=>removeLine(prev,id))}
    onClear={()=>updateCart(detail.store.id,()=>({}))}
    onApplyBudget={(quantities,budget)=>{
     if(!draftReady||missingCart||busy||!review.valid)return false;
     let applied=false;
     const saved=edit(owner,detail.store.id,current=>{
      const next=applyBudgetPlan(current,review.items,quantities,budget);
      if(!next)return current;
      applied=true;return next;
     },true);
     return applied&&saved;
    }}
    onMeasuredRecovery={(offer,measurement,pickup,requestId)=>{
     if(!scope)return;
     setMeasuredRecovery({scope,body:measuredCheckoutBody(detail.store.id,offer,measurement,pickup,requestId)});
     showRecovery(requestId);
    }}
    onMeasuredCheckout={(offer,measurement,pickup,requestId)=>{
     if(loading||checkingStore||busy||!scope||!canCheckout||!detail.store.pickupEnabled||!acceptsOrders(detail.store))return false;
     reserve(measuredCheckoutBody(detail.store.id,offer,measurement,pickup,requestId));
     return true;
    }}
    onCheckout={choice=>{if(!loading&&!checkingStore&&!missingCart&&review.valid&&acceptsOrders(detail.store))reserve({storeId:detail.store.id,requestId:uuid.v4(),items:review.items,...choice})}}/>
   </Stack>:<Loading/>}
 </Stack>;
}
