import {usePublicDiscount,PublicDiscountNotice,discountReview} from './usePublicDiscount';
import {InvoiceFooterContext} from './InvoiceFooter';
import type {BudgetQuantities} from '../cart/budget-plan';
// Store and cart composition adapted from Delivery Plus's ScreenHeader,
// Card, QuantityStepper and CartScreen patterns. BTHWANI retains its exact
// quantity drafts, offer review and server-owned checkout protocol.
import Feather from '@expo/vector-icons/Feather';
import { formatMoney,parseCoordinatePairInput,parseMoneyInput,validDraftText,type ReviewedCheckout,type StorePolicyRevisions,type CustomerAddress,type DeliveryDestinationInput,type DeliverySource,type HandoverMethod,type OrderQualification,type PickupSelection,type PublishedStore,type Session,type productClient } from '@bthwani/api-client';
import { motion } from '@bthwani/design-system';
import { Body,Button,Field,ItemTitle,Row,SectionTitle,Stack } from '@bthwani/ui/components';
import { useDesignTheme } from '@bthwani/ui/theme';
import { AddressLocation } from '@bthwani/ui/address-location';
import { useContext,useEffect,useMemo,useRef,useState } from 'react';
import { AccessibilityInfo,Animated,Platform,View,useWindowDimensions } from 'react-native';

import type { reviewCart } from '../cart/cart';
import { acceptsOrders } from "../discovery/stores/store-search";
import {storeFulfillment} from "@bthwani/api-client";
import { CouponPreview,type AppliedCouponPreview } from '@bthwani/ui/coupon-preview';
import {BudgetPreview} from './BudgetPreview';
import {BasketComparison} from './BasketComparison';
import {cashConfirmationKey} from './cash-confirmation';
import {StorePolicyReview,type useStorePolicyReview} from './StorePolicyReview';
import {NextOpening} from '../stores/NextOpening';
import {StoreBusinessContact} from '../stores/StoreBusinessContact';
import {BlockedStoreCart} from './BlockedStoreCart';
import {useStoreBusinessContact} from '../stores/useStoreBusinessContact';
import {savedDestinationAvailable} from './saved-destination';
import {DestinationLocationCheck} from './DestinationLocationCheck';
import {destinationReviewBlocks} from './destination-distance';
import {LocationPinPicker} from '@bthwani/ui/location-pin-picker';
import {useDeliveryBaseFee,useDeliveryThresholdReview} from './useDeliveryThresholdReview';
import {reviewPreparationNotes,updatePreparationNote,type PreparationNoteDraft} from './preparation-notes';
import {CheckoutWalletNotice} from '../finance/CheckoutWalletNotice';
import {PaymentMethodChoice} from './PaymentMethodChoice';
import {CheckoutConfirmButton} from './CheckoutConfirmButton';
import {StoreCouponRecipient} from '../stores/StoreCouponRecipient';

type Review=ReturnType<typeof reviewCart>;
function useSystemReducedMotion(){
 // Default to no motion until native preference is known.
 const [reduced,setReduced]=useState(true);
 useEffect(()=>{
  if(Platform.OS==='web'){
   const media=window.matchMedia('(prefers-reduced-motion: reduce)');
   const sync=()=>setReduced(media.matches);
   sync();media.addEventListener('change',sync);
   return ()=>media.removeEventListener('change',sync);
  }
  let alive=true;
  let eventSeen=false;
  const subscription=AccessibilityInfo.addEventListener('reduceMotionChanged',value=>{eventSeen=true;if(alive)setReduced(value)});
  void AccessibilityInfo.isReduceMotionEnabled().then(value=>{if(alive&&!eventSeen)setReduced(value)}).catch(()=>{});
  return ()=>{alive=false;subscription.remove()};
 },[]);
 return reduced;
}
function displayMoney(minor:number|bigint,currency:string){
 return `\u2066${formatMoney(minor,currency)}\u2069`;
}
function ReviewedTotal({label,total,currency}:{label:string;total:number;currency:string|undefined}){
 const [scale]=useState(()=>new Animated.Value(1));
 const reduced=useSystemReducedMotion();
 const previous=useRef(total);
 useEffect(()=>{
  const changed=previous.current!==total;
  previous.current=total;
  scale.stopAnimation();scale.setValue(1);
  if(reduced||!changed)return;
  const config={useNativeDriver:Platform.OS!=='web'};
  const pulse=Animated.sequence([
   Animated.timing(scale,{...config,toValue:motion.feedbackScale,duration:motion.fast}),
   Animated.timing(scale,{...config,toValue:1,duration:motion.standard}),
  ]);
  pulse.start();
  return ()=>pulse.stop();
 },[total,reduced,scale]);
 return <Row testID="checkout-reviewed-amount" alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
  <Body emphasis="strong">{label}</Body>
  <Animated.View style={{transform:[{scale}]}}><SectionTitle>{currency?displayMoney(total,currency):'—'}</SectionTitle></Animated.View>
 </Row>;
}

export type CheckoutChoice={onTheWayRequest?:string;automaticDiscountReview?:ReviewedCheckout['automaticDiscountReview'];quantityDiscountFingerprint?:string;gift?:ReviewedCheckout['gift'];deliveryThresholdReview?:ReviewedCheckout['deliveryThresholdReview'];items?:ReviewedCheckout['items'];storePolicyRevisions?:StorePolicyRevisions;campaignId?:number;expectedTotalMinor?:number;savedAddressId?:number;handoverMethod?:HandoverMethod;deliverySource?:DeliverySource;deliveryDestination?:DeliveryDestinationInput;pickupSelection?:PickupSelection;couponCode?:string;paymentMode?:'cash'|'wallet'|'mixed';walletMinor?:number;riskConfirmed?:boolean};

function cartItemsCountLabel(count:number){
 if(count===1)return 'صنف واحد';
 if(count===2)return 'صنفان';
 if(count>=3&&count<=10)return `${count} أصناف`;
 return `${count} صنفًا`;
}

// Keep checkout inputs when the Store invoice is dismissed and reopened.
export function useCartReviewDraft(store?:PublishedStore,noteOwner?:string,lineKeys?:string){
 const [onWayDraft,setOnWayDraft]=useState<{owner:string;text:string}>();
 useEffect(()=>setOnWayDraft(current=>current?.owner===noteOwner?current:undefined),[noteOwner]);
 const onWay=onWayDraft?.owner===noteOwner?onWayDraft:undefined;
 function toggleOnWay(){if(noteOwner)setOnWayDraft(current=>current?.owner===noteOwner?undefined:{owner:noteOwner,text:''})}
 function setOnWay(text:string){if(noteOwner)setOnWayDraft({owner:noteOwner,text})}
 const [giftDraft,setGiftDraft]=useState<{owner:string;message:string}>();
 useEffect(()=>setGiftDraft(current=>current?.owner===noteOwner?current:undefined),[noteOwner]);
 const gift=giftDraft?.owner===noteOwner?giftDraft:undefined;
 function setGiftMessage(message:string){if(noteOwner)setGiftDraft({owner:noteOwner,message})}
 function toggleGift(){if(noteOwner)setGiftDraft(current=>current?.owner===noteOwner?undefined:{owner:noteOwner,message:''})}
 const [noteDraft,setNoteDraft]=useState<PreparationNoteDraft>();
 useEffect(()=>{
  setNoteDraft(current=>{
   if(!current||current.owner!==noteOwner)return undefined;
   if(lineKeys===undefined)return current;
   const ids=new Set(lineKeys.split(',').filter(Boolean).map(Number));
   const values=Object.fromEntries(Object.entries(current.values).filter(([id])=>ids.has(Number(id))));
   return {...current,values};
  });
 },[noteOwner,lineKeys]);
 function setPreparationNote(id:number,value:string,identityVersion:string,confirmIdentity=false){
  if(noteOwner)setNoteDraft(current=>updatePreparationNote(current,noteOwner,id,value,identityVersion,confirmIdentity));
 }
 const [deliverySource,setDeliverySource]=useState<DeliverySource>();
 const [selectedAreaId,setSelectedAreaId]=useState<number|undefined>(()=>store?.serviceAreas.length===1?store.serviceAreas[0]?.serviceAreaId:undefined);
 const [recipientName,setRecipientName]=useState('');
 const [street,setStreet]=useState<{areaId:number;value:string}>();
 const [savedSelection,setSavedSelection]=useState<{scope?:string;address:CustomerAddress}>();
 const [selectedPin,setSelectedPin]=useState<{scope?:string;areaId:number;address:string;latitude:string;longitude:string}>();
 const [showDestinationPin,setShowDestinationPin]=useState(false);
 const [locationReview,setLocationReview]=useState<{key:string;confirmed:boolean}|null>(null);
 const [pickupSelection,setPickupSelection]=useState<PickupSelection>();
 const [couponState,setCouponState]=useState<{scope:string;coupon:AppliedCouponPreview}|null>(null);
 const [confirmedCash,setConfirmedCash]=useState<string|null>(null);
 const [walletInput,setWalletInput]=useState('');
 const [cashSelection,setCashSelection]=useState<string|null>(null);
 return {onWay,toggleOnWay,setOnWay,gift,setGiftMessage,toggleGift,noteDraft,noteOwner,setPreparationNote,deliverySource,setDeliverySource,selectedAreaId,setSelectedAreaId,recipientName,setRecipientName,street,setStreet,
  savedSelection,setSavedSelection,selectedPin,setSelectedPin,showDestinationPin,setShowDestinationPin,locationReview,setLocationReview,
  pickupSelection,setPickupSelection,couponState,setCouponState,confirmedCash,setConfirmedCash,walletInput,setWalletInput,cashSelection,setCashSelection};
}

export function CartReview({discountRevision=0,fixedItems=false,onRefreshOffers,policies,api,session,scope,review,busy,locked,canCheckout,signedIn,store,draft,handoverMethod,onHandoverMethodChange:setHandoverMethod,savedAddresses,onRefreshSavedAddresses,onRemove,onClear,onApplyBudget,onCheckout}:{
 discountRevision?:number;fixedItems?:boolean;onRefreshOffers?:()=>void;policies:ReturnType<typeof useStorePolicyReview>;draft:ReturnType<typeof useCartReviewDraft>;
 api?:ReturnType<typeof productClient>;session?:Session;scope?:string;review:Review;busy:boolean;locked:boolean;canCheckout:boolean;signedIn:boolean;store:PublishedStore;handoverMethod:HandoverMethod;onHandoverMethodChange:(method:HandoverMethod)=>void;savedAddresses:CustomerAddress[];onRefreshSavedAddresses:()=>void;onRemove:(id:number)=>void;onClear:()=>void;onApplyBudget:(quantities:BudgetQuantities,budget:number)=>boolean;onCheckout:(choice:CheckoutChoice)=>void;
}){
 const theme=useDesignTheme();
 const {width,fontScale}=useWindowDimensions();
 const compactPaymentChoices=width>=320&&fontScale<=1.3;
 const [confirmClear,setConfirmClear]=useState(false);
 const [showInvoiceDetails,setShowInvoiceDetails]=useState(false);
 const [showDiscountOptions,setShowDiscountOptions]=useState(false);
 const [showCoupon,setShowCoupon]=useState(false);
 const [showComparisons,setShowComparisons]=useState(false);
 const [showExtras,setShowExtras]=useState(false);
 const [editingAddress,setEditingAddress]=useState(false);
 const [openNotes,setOpenNotes]=useState<Set<number>>(new Set());
 const businessContact=useStoreBusinessContact(api,store.id);
 const fulfillment=storeFulfillment(store);
 const storeDeliveryOk=fulfillment.storeDelivery;
 const platformDeliveryOk=fulfillment.platformDelivery;
 const {deliverySource,setDeliverySource,selectedAreaId,setSelectedAreaId,recipientName,setRecipientName,street,setStreet,
  savedSelection,setSavedSelection,selectedPin,setSelectedPin,showDestinationPin,setShowDestinationPin,locationReview,setLocationReview,
  pickupSelection,setPickupSelection,couponState,setCouponState,confirmedCash,setConfirmedCash,walletInput,setWalletInput,
  cashSelection,setCashSelection}=draft;
 const notes=reviewPreparationNotes(review.items,review.preparationNoteAllowed,draft.noteDraft,draft.noteOwner);
 const noteValues=draft.noteDraft&&draft.noteDraft.owner===draft.noteOwner?draft.noteDraft.values:{};
 const couponScope=JSON.stringify([store.id,review.total,review.currency,review.items.map(i=>[i.itemId,i.quantity,i.expected.priceMinor,i.expected.catalogIdentityVersion])]);
 const appliedCoupon=couponState?.scope===couponScope?couponState.coupon:null;
 const quoteMethod=store.pickupEnabled&&(!fulfillment.delivery||handoverMethod==='pickup')?'pickup':'delivery';
 const autoDiscount=usePublicDiscount(api,store.id,review.valid?review.total:null,review.currency,!!api&&!appliedCoupon,scope,discountRevision,session,review.items.map(i=>({itemId:i.itemId,quantity:i.quantity})),quoteMethod);
 const canOrder=acceptsOrders(store);
 const requiresPickup=review.valid&&(appliedCoupon?.finalSubtotalMinor??autoDiscount.quote?.finalSubtotalMinor??review.total)===0;
 const pickupBlocked=requiresPickup&&!store.pickupEnabled;
 const supportsDeliveryChoice=!requiresPickup&&fulfillment.delivery;
 const effectiveMethod:HandoverMethod|undefined=supportsDeliveryChoice?(store.pickupEnabled?handoverMethod:'delivery'):(store.pickupEnabled?'pickup':undefined);
 const selectedSourceAvailable=deliverySource==='store'?storeDeliveryOk:platformDeliveryOk;
 const effectiveSource=deliverySource===undefined?
  (platformDeliveryOk?'bthwani':storeDeliveryOk?'store':undefined):
  (selectedSourceAvailable?deliverySource:undefined);
 const effectiveAreaId=store.serviceAreas.some(area=>area.serviceAreaId===selectedAreaId)?selectedAreaId:(store.serviceAreas.length===1?store.serviceAreas[0]?.serviceAreaId:undefined);
 const address=street&&street.areaId===effectiveAreaId?street.value:'';
 const payableTotal=appliedCoupon?.finalSubtotalMinor??autoDiscount.quote?.finalSubtotalMinor??review.total;
 const eligibilityScope=signedIn&&scope&&review.valid&&payableTotal!==null&&payableTotal>=0&&review.currency
  ? `${scope}:${store.id}:${review.currency}` : null;
 const [attempt,setAttempt]=useState(0);
 const thresholdReview=useDeliveryThresholdReview(api,store.id,effectiveMethod==='delivery',attempt);
 const baseFeeReview=useDeliveryBaseFee(api,effectiveAreaId,effectiveMethod==='delivery',attempt);
 const baseFeeResult=baseFeeReview.result;
 const baseFee=baseFeeResult&&'fee' in baseFeeResult?baseFeeResult.fee:undefined;
 const baseFeeCurrencyMismatch=!!baseFee?.currency&&!!review.currency&&baseFee.currency!==review.currency;
 const baseFeeBlocked=effectiveMethod==='delivery'&&(!baseFee||baseFeeCurrencyMismatch||((baseFee.baseFeeMinor??0)>0));
 const deliveryFeeLabel=effectiveAreaId===undefined?'اختر منطقة التوصيل':
  !baseFeeResult?'جارٍ التحقق…':'failed' in baseFeeResult?'تعذّر التحقق':
  !baseFee||baseFee.baseFeeMinor===null||!baseFee.currency?'لا رسوم حاليًا · أجرة المنطقة غير محددة':
  baseFeeCurrencyMismatch?'عملة الأجرة لا تطابق عملة الطلب':
  baseFee.baseFeeMinor>0?`أجرة المنطقة الأساسية · ${displayMoney(baseFee.baseFeeMinor,baseFee.currency)}`:
  displayMoney(0,baseFee.currency);
 const amountLabel=autoDiscount.ready&&effectiveMethod&&!baseFeeBlocked?'إجمالي الطلب':
  review.total!==null&&payableTotal!==null&&payableTotal<review.total?'إجمالي الأصناف بعد الخصم':'إجمالي الأصناف';
 const thresholdResult=thresholdReview.result;
 const thresholdPolicy=thresholdResult&&'policy' in thresholdResult?thresholdResult.policy:undefined;
 const thresholdCurrencyMismatch=!!thresholdPolicy?.currency&&thresholdPolicy.currency!==review.currency;
 const belowDeliveryMinimum=!!thresholdPolicy&&!thresholdPolicy.requiresReview&&!thresholdCurrencyMismatch&&
  thresholdPolicy.minimumMinor!=null&&payableTotal!==null&&payableTotal<thresholdPolicy.minimumMinor;
 const thresholdBlocked=effectiveMethod==='delivery'&&(!thresholdPolicy||thresholdPolicy.requiresReview||thresholdCurrencyMismatch||belowDeliveryMinimum);
 const requestScope=useMemo(()=>eligibilityScope?{key:eligibilityScope,attempt,api}:null,[eligibilityScope,attempt,api]);
 const [availability,setAvailability]=useState<{scope:NonNullable<typeof requestScope>;state:'wallet'|'cash'|'pickup_cash'|'pickup_choice'|'mixed'|'choice'|'agreement_gap'}|{scope:NonNullable<typeof requestScope>;failed:true}|null>(null);
 const [paymentSelection,setPaymentSelection]=useState<{scope:string;mode:'wallet'|'cash'|'mixed'}>();
 const currentAvailability=availability?.scope===requestScope?availability:null;
 const availableMode=currentAvailability&&'state' in currentAvailability?currentAvailability.state:undefined;
 const platformDelivery=effectiveMethod==='delivery'&&effectiveSource==='bthwani';
 const platformFunded=autoDiscount.quote?.discount?.fundingSource==='platform';
 const pickupChoice=availableMode==='pickup_choice'&&effectiveMethod==='pickup';
 const selectedMode=availableMode==='choice'||pickupChoice
  ? (paymentSelection&&paymentSelection.scope===eligibilityScope&&
     (paymentSelection.mode==='wallet'||platformDelivery||pickupChoice)?paymentSelection.mode:undefined)
  : availableMode==='pickup_cash'?(effectiveMethod==='pickup'?'cash':undefined):availableMode==='pickup_choice'?undefined:availableMode;
 const walletMinor=review.currency?parseMoneyInput(walletInput,review.currency):null;
 const mixedRequired=selectedMode==='mixed'&&payableTotal!==null&&payableTotal>0;
 const validWalletShare=walletMinor!==null&&walletMinor>0&&payableTotal!==null&&walletMinor<payableTotal;
 const selectionScope=eligibilityScope&&payableTotal!==null&&payableTotal>0&&((effectiveMethod==='delivery'&&effectiveSource==='bthwani')||((availableMode==='pickup_cash'||pickupChoice)&&effectiveMethod==='pickup'))&&(!mixedRequired||validWalletShare)
  ? JSON.stringify([eligibilityScope,payableTotal,mixedRequired?walletMinor:'cash',review.items,
     effectiveAreaId,address,recipientName,selectedPin,savedSelection,pickupSelection,effectiveMethod]) : null;
 const cashScope=eligibilityScope&&payableTotal!==null&&payableTotal>0&&(platformDelivery||pickupChoice)
  ? JSON.stringify([eligibilityScope,payableTotal,'cash',review.items,
     effectiveAreaId,address,recipientName,selectedPin,savedSelection,pickupSelection,effectiveMethod]):null;
 const choosePayment=(mode:'wallet'|'cash'|'mixed')=>{
  if(!eligibilityScope||!(availableMode==='choice'||pickupChoice)||(mode!=='wallet'&&(!platformDelivery&&!pickupChoice||platformFunded)))return;
  setPaymentSelection({scope:eligibilityScope,mode});
  setCashSelection(mode==='cash'?cashScope:null);setConfirmedCash(null);setWalletInput('');
 };
 useEffect(()=>{void eligibilityScope;setWalletInput('');setCashSelection(null);setConfirmedCash(null)},[eligibilityScope, setConfirmedCash, setWalletInput, setCashSelection]);
 useEffect(()=>{
  if(!platformDelivery&&!pickupChoice)setPaymentSelection(value=>value&&value.mode!=='wallet'?undefined:value);
 },[platformDelivery,pickupChoice]);
 const previousBusy=useRef(busy);
 const recheckAvailability=()=>{
  setAvailability(null);setCashSelection(null);setAttempt(n=>n+1);
 };
 useEffect(()=>{
  if(previousBusy.current&&!busy){
   setAvailability(null);setCashSelection(null);setAttempt(n=>n+1);
  }
  previousBusy.current=busy;
 },[busy, setCashSelection]);
 useEffect(()=>{
  setCashSelection(value=>value===selectionScope?value:null);
 },[selectionScope, setCashSelection]);
 useEffect(()=>{
  if(!requestScope||!api||!review.currency)return;
  let active=true;
  const currency=review.currency;
  void api.checkoutPaymentReadiness(store.id,currency).then(result=>{
   if(active)setAvailability({scope:requestScope,state:result.state});
  }).catch(()=>{if(active)setAvailability({scope:requestScope,failed:true})});
  return ()=>{active=false};
 },[api,requestScope,store.id,review.currency]);
 const agreementGap=!!currentAvailability&&'state' in currentAvailability&&currentAvailability.state==='agreement_gap';
 const cashRequired=payableTotal!==null&&payableTotal>0&&selectedMode==='cash';
 const platformCollectionRequired=cashRequired||mixedRequired;
 const eligibilityBlocked=signedIn&&review.valid&&(!eligibilityScope||!currentAvailability||'failed' in currentAvailability||agreementGap||
  ((availableMode==='choice'||pickupChoice)&&!requiresPickup&&!selectedMode)||(availableMode==='pickup_choice'&&!pickupChoice)||(availableMode==='pickup_cash'&&effectiveMethod!=='pickup')||
  (platformFunded&&(cashRequired||mixedRequired))||((cashRequired||mixedRequired)&&(!selectionScope||cashSelection!==selectionScope)));

 useEffect(()=>{
  setStreet(value=>value?.areaId===effectiveAreaId?value:undefined);
 },[effectiveAreaId, setStreet]);
 const trimmedRecipient=recipientName.trim();
 const trimmedAddress=address.trim();
 const deliveryValid=effectiveSource!==undefined&&effectiveAreaId!==undefined&&
  trimmedRecipient.length>0&&Array.from(trimmedRecipient).length<=100&&validDraftText(trimmedRecipient)&&
  trimmedAddress.length>0&&Array.from(trimmedAddress).length<=240&&validDraftText(trimmedAddress);
 const branches=store.pickupLocations??[];
 const stalePickup=effectiveMethod==='pickup'&&pickupSelection!==undefined&&
  !branches.some(location=>location.branchId===pickupSelection.branchId&&location.revision===pickupSelection.revision);
 const pinDraft=selectedPin&&selectedPin.scope===scope&&selectedPin.areaId===effectiveAreaId&&selectedPin.address===trimmedAddress?selectedPin:undefined;
 const pinPair=pinDraft?parseCoordinatePairInput(pinDraft.latitude,pinDraft.longitude):'invalid';
 const pin=pinPair!=='invalid'&&pinPair.lat!==null&&pinPair.lng!==null?{latitude:pinPair.lat,longitude:pinPair.lng}:undefined;
 const selectedSnapshot=savedSelection&&savedSelection.scope===scope&&savedSelection.address.serviceAreaId===effectiveAreaId&&
  savedSelection.address.address===trimmedAddress&&savedSelection.address.recipientName===trimmedRecipient?savedSelection.address:undefined;
 const staleAddress=!!selectedSnapshot&&!savedDestinationAvailable(selectedSnapshot,savedAddresses);
 const selectedAddress=staleAddress?undefined:selectedSnapshot;
 const initializedAddress=useRef<string|null>(null);
 useEffect(()=>{
  if(!signedIn||!scope||effectiveMethod!=='delivery')return;
  const key=JSON.stringify([scope,store.id]);
  if(initializedAddress.current===key)return;
  // Preserve manual input and any explicit selection, including during a late address refresh.
  if(savedSelection||recipientName.trim()||street?.value.trim()){
   initializedAddress.current=key;return;
  }
  const address=savedAddresses.find(item=>item.isDefault&&item.serviceAreaActive&&
   store.serviceAreas.some(area=>area.serviceAreaId===item.serviceAreaId));
  if(!address)return;
  initializedAddress.current=key;
  setSavedSelection({scope,address});setSelectedAreaId(address.serviceAreaId);
  setRecipientName(address.recipientName);setStreet({areaId:address.serviceAreaId,value:address.address});
  setSelectedPin(address.latitude!=null&&address.longitude!=null?
   {scope,areaId:address.serviceAreaId,address:address.address,latitude:String(address.latitude),longitude:String(address.longitude)}:undefined);
 },[signedIn,scope,store.id,store.serviceAreas,effectiveMethod,savedSelection,recipientName,street,
  savedAddresses,setSavedSelection,setSelectedAreaId,setRecipientName,setStreet,setSelectedPin]);
 const locationKey=effectiveMethod==='delivery'&&pin&&!staleAddress?
  JSON.stringify([scope,store.id,effectiveSource,effectiveAreaId,trimmedAddress,trimmedRecipient,pin.latitude,pin.longitude]):null;
 useEffect(()=>{setLocationReview(current=>current?.key===locationKey?current:null)},[locationKey, setLocationReview]);
 const baseChoice:CheckoutChoice=effectiveMethod==='delivery'&&effectiveSource!==undefined&&effectiveAreaId!==undefined?
  {handoverMethod:'delivery',deliverySource:effectiveSource,...(selectedAddress?{savedAddressId:selectedAddress.id}:{}),deliveryDestination:{serviceAreaId:effectiveAreaId,address:trimmedAddress,recipientName:trimmedRecipient,...(pin?{latitude:pin.latitude,longitude:pin.longitude}:{})}}:
  effectiveMethod==='pickup'?{handoverMethod:'pickup',...(pickupSelection===undefined?{}:{pickupSelection})}:{};
 const baseCheckout:CheckoutChoice={...baseChoice,...(effectiveMethod==='delivery'&&thresholdPolicy&&thresholdPolicy.version>0&&!thresholdBlocked?
  {deliveryThresholdReview:{version:thresholdPolicy.version,platformVersion:thresholdPolicy.platformVersion}}:{}),...(policies.revisions?{storePolicyRevisions:policies.revisions}:{}),...(payableTotal===null?{}:{expectedTotalMinor:payableTotal}),...(appliedCoupon?.quantityFingerprint||autoDiscount.quote?.discount?.quantityFingerprint?{quantityDiscountFingerprint:appliedCoupon?.quantityFingerprint??autoDiscount.quote?.discount?.quantityFingerprint}:{}),...(appliedCoupon?{couponCode:appliedCoupon.code}:autoDiscount.quote?{automaticDiscountReview:discountReview(autoDiscount.quote)}:{}),
  ...(mixedRequired&&selectionScope&&cashSelection===selectionScope&&walletMinor!==null?{paymentMode:'mixed' as const,walletMinor}:
   cashRequired&&selectionScope&&cashSelection===selectionScope?{paymentMode:'cash' as const}:
   (availableMode==='choice'||pickupChoice)&&selectedMode==='wallet'&&!requiresPickup?{paymentMode:'wallet' as const}:{})};
 const cashSelected=baseCheckout.paymentMode==='cash'||baseCheckout.paymentMode==='mixed';
 const qualificationScope=cashSelected&&scope&&session&&api?scope:null;
 const [qualification,setQualification]=useState<{scope:string;value:OrderQualification}|{scope:string;failed:true}>();
 const [qualificationRetry,setQualificationRetry]=useState(0);
 // Each account and each explicit retry gets a fresh read. Ignore late replies.
 // biome-ignore lint/correctness/useExhaustiveDependencies: retry repeats the qualification read
 useEffect(()=>{
  setQualification(undefined);
  if(!qualificationScope||!session||!api)return;
  let active=true;
  void api.orderQualification(session).then(
   value=>{if(active)setQualification({scope:qualificationScope,value})},
   ()=>{if(active)setQualification({scope:qualificationScope,failed:true})}
  );
  return ()=>{active=false};
 },[api,session,qualificationScope,qualificationRetry]);
 const currentQualification=qualification?.scope===qualificationScope?qualification:undefined;
 const needsCashConfirmation=!!currentQualification&&'value' in currentQualification&&
  currentQualification.value.verifiedSuccessfulOrderCount<3;
 const confirmationKey=cashSelected&&scope?cashConfirmationKey(scope,store.id,review.items,baseCheckout,payableTotal):null;
 useEffect(()=>setConfirmedCash(current=>current===confirmationKey?current:null),[confirmationKey, setConfirmedCash]);
 const cashConfirmed=!!confirmationKey&&confirmedCash===confirmationKey;
 const riskBlocked=cashSelected&&(!currentQualification||'failed' in currentQualification||
  (needsCashConfirmation&&!cashConfirmed));
 const onWayText=platformDelivery?draft.onWay?.text.trim():undefined;
 const onWayInvalid=platformDelivery&&!!draft.onWay&&(!onWayText||!validDraftText(onWayText)||Array.from(onWayText).length>300);
 const giftMessage=draft.gift?.message.trim()??'';
 const giftInvalid=!!draft.gift&&(!validDraftText(giftMessage)||Array.from(giftMessage).length>300);
 const checkoutChoice:CheckoutChoice={...baseCheckout,...(onWayText&&!onWayInvalid?{onTheWayRequest:onWayText}:{}),...(draft.gift?{gift:giftMessage?{message:giftMessage}:{}}:{}),...(notes.items.some(item=>'preparationNote' in item)?{items:notes.items}:{}),...(needsCashConfirmation&&cashConfirmed?{riskConfirmed:true}:{})};
 const setInvoiceFooter=useContext(InvoiceFooterContext);
 const contactBlocked=!businessContact.contact||businessContact.contact.contactOnly;
 const checkoutDisabled=!autoDiscount.ready||onWayInvalid||giftInvalid||contactBlocked||!policies.ready||busy||locked||!canCheckout||!review.valid||notes.blocked.length>0||!canOrder||pickupBlocked||stalePickup||thresholdBlocked||baseFeeBlocked||eligibilityBlocked||riskBlocked||destinationReviewBlocks(locationReview,locationKey)||(effectiveMethod==='delivery'&&(!deliveryValid||staleAddress));
 const checkoutHint=belowDeliveryMinimum?
  (thresholdPolicy?.minimumMinor!=null&&thresholdPolicy.currency&&payableTotal!==null
   ?`أضف أصنافًا بقيمة ${displayMoney(thresholdPolicy.minimumMinor-payableTotal,thresholdPolicy.currency)} لبلوغ حد التوصيل أو اختر الاستلام.`
   :'أضف أصنافًا لبلوغ حد التوصيل أو اختر الاستلام.'):
  agreementGap?'اتفاقية الدفع لهذا المتجر غير متاحة حاليًا.':
  !!currentAvailability&&'failed' in currentAvailability?'تعذّر التحقق من الدفع. أعد التحقق في قسم الدفع.':
  availableMode==='choice'&&!requiresPickup&&!selectedMode?'اختر طريقة الدفع قبل تأكيد الطلب.':
  mixedRequired&&!validWalletShare?'أدخل مبلغ المحفظة لإكمال الدفع المختلط.':
  mixedRequired&&validWalletShare&&cashSelection!==selectionScope?'اعتمد تقسيم الدفع للمتابعة.':
  eligibilityBlocked?'راجع طريقة الدفع قبل التأكيد.':
  effectiveMethod==='delivery'&&(!deliveryValid||staleAddress)?'أكمل عنوان المستلم وراجع موقع التوصيل.':
  stalePickup?'اختر موقع استلام متاحًا.':
  thresholdBlocked||baseFeeBlocked?'راجع شروط التوصيل وأجرة المنطقة.':
  riskBlocked?'أكّد تفاصيل الدفع النقدي.':
  onWayInvalid?'اكتب طلبًا صالحًا لا يتجاوز 300 حرف أو أزل الطلب الإضافي.':
  giftInvalid?'راجع رسالة الهدية.':
  notes.blocked.length?'راجع ملاحظات التحضير.':undefined;
 const choosePickupFixRef=useRef(()=>{});
 choosePickupFixRef.current=()=>setHandoverMethod('pickup');
 const choosePickupFix=useMemo(()=>({label:'اختيار الاستلام',onPress:()=>choosePickupFixRef.current()}),[]);
 const recheckPaymentFixRef=useRef(()=>{});
 recheckPaymentFixRef.current=recheckAvailability;
 const recheckPaymentFix=useMemo(()=>({label:'إعادة التحقق',onPress:()=>recheckPaymentFixRef.current()}),[]);
 const checkoutFix=belowDeliveryMinimum&&store.pickupEnabled&&!busy?choosePickupFix:
  (!!currentAvailability&&'failed' in currentAvailability&&!busy)?recheckPaymentFix:undefined;
 const submitRef=useRef(()=>{});
 submitRef.current=()=>{if(!checkoutDisabled)onCheckout(checkoutChoice)};
 const submit=useMemo(()=>()=>submitRef.current(),[]);
 const confirmLabel=policies.revisions&&Object.values(policies.revisions).some(Boolean)?'تأكيد الطلب وفق الشروط المعروضة':'تأكيد الطلب';
 const footerTotal=review.currency&&payableTotal!==null?displayMoney(payableTotal,review.currency):'—';
 const compactInvoice=!!setInvoiceFooter&&signedIn&&review.valid&&!!review.currency&&payableTotal!==null;
 useEffect(()=>{
  if(!setInvoiceFooter)return;
  setInvoiceFooter(signedIn&&review.lines.length&&!contactBlocked?{total:footerTotal,amountLabel,disabled:checkoutDisabled,submit,label:confirmLabel,hint:checkoutHint,fix:checkoutFix}:null);
  return ()=>setInvoiceFooter(null);
 },[setInvoiceFooter,signedIn,review.lines.length,footerTotal,amountLabel,checkoutDisabled,contactBlocked,submit,confirmLabel,checkoutHint,checkoutFix]);
 if(!review.lines.length)return null;
 if(contactBlocked)return <Stack background="surface" radius="panel" borderWidth={1} borderColor="border" padding="lg" gap="md">
  {businessContact.contact===null?<><Body role="alert" color="warning">تعذّر التحقق من إمكانية الطلب من المتجر.</Body>
   {api?<Button variant="secondary" onPress={businessContact.retry}>إعادة التحقق</Button>:null}</>:
   businessContact.contact?.contactOnly&&api?<>
    <Body role="status" color="warning">هذا المتجر متاح للتواصل فقط. لا يمكن تأكيد الطلب من السلة.</Body>
    <StoreBusinessContact contact={businessContact.contact}/>
   </>:<Body role="status" color="muted">جارٍ التحقق من إمكانية الطلب…</Body>}
  <BlockedStoreCart review={review} fixedItems={fixedItems} busy={busy} locked={locked} onRemove={onRemove} onClear={onClear}/>
 </Stack>;
 return <Stack gap="md">
  <Stack background="surface" radius="card" borderWidth={1} borderColor="border" padding="sm" gap="xs">
  <Row alignItems="center" justifyContent="space-between" gap="xs" flexWrap="wrap">
   <Stack gap="xs">
    <ItemTitle>{store.name}</ItemTitle>
    <Body size="caption" color="muted">سلة المتجر · {cartItemsCountLabel(review.lines.length)}</Body>
   </Stack>
   {!fixedItems&&!confirmClear?<Button compact variant="secondary" disabled={busy||locked} onPress={()=>setConfirmClear(true)}>إفراغ السلة</Button>:null}
  </Row>
  {review.lines.map(line=><Stack key={line.itemId} testID={`cart-line-${line.itemId}`} borderTopWidth={1} borderColor="border" padding="sm" gap="xs">
   <Row alignItems="center" justifyContent="space-between" gap="sm" flexWrap="wrap">
    <Stack flex={1} gap="xs">
     <Body emphasis="strong">{line.expected.title}</Body>
     <Body size="caption" color="muted">{line.raw} × {line.expected.unit} · {displayMoney(line.expected.priceMinor,line.expected.currency)} للوحدة</Body>
    </Stack>
    {review.lineTotals[line.itemId]!==undefined&&!review.overflow?<Body emphasis="strong">{displayMoney(review.lineTotals[line.itemId]!,line.expected.currency)}</Body>:null}
   </Row>
   {review.errors[line.itemId]==='missing'?<>
    <Body role="alert" color="danger">هذا العرض غير متاح الآن.</Body>
    {!fixedItems?<Button variant="danger" compact disabled={busy||locked} onPress={()=>onRemove(line.itemId)}>إزالة العرض غير المتاح</Button>:null}
   </>:null}
   {review.errors[line.itemId]==='hours'?<Stack gap="xs">
    <Body role="alert" color="warning">هذا العرض خارج ساعات الطلب المحددة.</Body>
    {onRefreshOffers?<Button compact variant="secondary" onPress={onRefreshOffers}>تحديث أوقات العروض</Button>:null}
    {!fixedItems?<Button compact variant="danger" disabled={busy||locked} onPress={()=>onRemove(line.itemId)}>إزالة العرض من السلة</Button>:null}
   </Stack>:null}
   {fixedItems&&review.errors[line.itemId]==='changed'?<Body role="alert" color="warning">تغيّر العرض منذ إنشاء المسودة. اطلب من المتجر إنشاء مسودة محدثة.</Body>:null}
   {draft.noteOwner&&review.preparationNoteAllowed.has(line.itemId)?<>
    {openNotes.has(line.itemId)||noteValues[line.itemId]?.text||notes.blocked.includes(line.itemId)?
     <Field label={`ملاحظة تحضير اختيارية · ${line.expected.title}`}
      value={noteValues[line.itemId]?.text??''} maxLength={600} disabled={busy||locked}
      onChangeText={value=>draft.setPreparationNote(line.itemId,value,review.preparationNoteAllowed.get(line.itemId)??'')}/>:
     <Stack alignItems="flex-start"><Button compact variant="ghost" disabled={busy||locked} onPress={()=>setOpenNotes(old=>new Set(old).add(line.itemId))}>إضافة ملاحظة تحضير</Button></Stack>}
   </>:null}
   {notes.blocked.includes(line.itemId)?<Stack gap="xs">
    <Body role="alert" color="warning">{!review.preparationNoteAllowed.has(line.itemId)?'لم يعد المتجر يسمح بملاحظة هذا الصنف. أزلها للمتابعة.':
     noteValues[line.itemId]?.identityVersion!==review.preparationNoteAllowed.get(line.itemId)?'تغيّرت هوية الصنف. راجع الملاحظة وأكّدها للصنف الحالي.':'اكتب ملاحظة صالحة لا تتجاوز 300 حرف.'}</Body>
    {review.preparationNoteAllowed.has(line.itemId)&&noteValues[line.itemId]?.identityVersion!==review.preparationNoteAllowed.get(line.itemId)?
     <Button compact variant="secondary" disabled={busy||locked} onPress={()=>draft.setPreparationNote(line.itemId,noteValues[line.itemId]?.text??'',review.preparationNoteAllowed.get(line.itemId)??'',true)}>تأكيد الملاحظة للصنف الحالي</Button>:null}
    <Button compact variant="secondary" disabled={busy||locked} onPress={()=>draft.setPreparationNote(line.itemId,'','')}>إزالة ملاحظة الصنف</Button>
   </Stack>:null}
  </Stack>)}
  {draft.noteOwner&&draft.gift?<Field label="رسالة شخصية اختيارية لمستلم الهدية" value={draft.gift.message} maxLength={600}
   disabled={busy||locked} error={giftInvalid?'اكتب رسالة صالحة لا تتجاوز 300 حرف.':undefined} onChangeText={draft.setGiftMessage}/>:null}
  {draft.noteOwner?<Stack gap="xs" borderTopWidth={1} borderColor="border" padding="xs">
   <Stack alignItems="flex-start">
    <Button compact variant="ghost" expanded={showExtras||!!draft.gift||!!(platformDelivery&&draft.onWay)} disabled={busy||locked}
     onPress={()=>setShowExtras(value=>!value)}>
     {showExtras||!!draft.gift||!!(platformDelivery&&draft.onWay)?'إخفاء خيارات إضافية':'خيارات إضافية للطلب'}
    </Button>
   </Stack>
   {showExtras||!!draft.gift||!!(platformDelivery&&draft.onWay)?<Row gap="xs" flexWrap="wrap">
    <Button compact variant={draft.gift?'tonal':'secondary'} selected={!!draft.gift} disabled={busy||locked} onPress={draft.toggleGift}>
     {draft.gift?'إزالة خيار الهدية':'إضافة كهدية'}
    </Button>
    {platformDelivery?<Button compact variant={draft.onWay?'tonal':'secondary'} selected={!!draft.onWay} disabled={busy||locked} onPress={draft.toggleOnWay}>
     {draft.onWay?'إزالة طلب على طريقي':'طلب على طريقي'}
    </Button>:null}
   </Row>:null}
  </Stack>:null}
  {review.mixed?<Body role="alert" color="danger">اختر عروضًا بعملة واحدة في الطلب.</Body>:null}
  {review.tooMany?<Body role="alert" color="danger">لا يمكن أن يتجاوز الطلب 50 صنفًا.</Body>:null}
  {review.overflow?<Body role="alert" color="danger">خفّض الكمية لتقليل الإجمالي.</Body>:null}
  </Stack>
  {!appliedCoupon&&review.valid?<PublicDiscountNotice review={autoDiscount} currency={review.currency} itemNames={Object.fromEntries(review.items.map(i=>[i.itemId,i.expected.title]))}/>:null}
  {api&&review.valid&&review.currency&&!appliedCoupon?<Stack alignItems="flex-start">
   <Button compact variant="ghost" expanded={showDiscountOptions} disabled={busy||locked}
    onPress={()=>setShowDiscountOptions(value=>!value)}>{showDiscountOptions?'إخفاء خيارات الخصم':'خيارات الخصم والقسائم'}</Button>
  </Stack>:null}
  <View style={{display:showDiscountOptions||appliedCoupon?'flex':'none'}}
   accessibilityElementsHidden={!showDiscountOptions&&!appliedCoupon}
   importantForAccessibility={!showDiscountOptions&&!appliedCoupon?'no-hide-descendants':'auto'}>
   <Stack gap="sm" padding="sm" borderTopWidth={1} borderColor="border">
   {review.valid?<Row alignItems="center" justifyContent="space-between" gap="xs" flexWrap="wrap">
    <ItemTitle>الخصومات</ItemTitle>
    <Row alignItems="center" gap="xs" flexWrap="wrap">
     {!fixedItems&&api&&review.currency?<Button compact variant={showComparisons?'tonal':'secondary'} expanded={showComparisons} onPress={()=>setShowComparisons(v=>!v)}>
      {showComparisons?'إخفاء المقارنات':'مقارنة الأسعار والميزانية'}</Button>:null}
     {api&&review.total!==null&&review.total>0&&review.currency?<Button compact variant={showCoupon||!!appliedCoupon?'tonal':'secondary'} expanded={showCoupon||!!appliedCoupon} onPress={()=>setShowCoupon(v=>!v)} disabled={!!appliedCoupon}>
      {appliedCoupon?'الكوبون مطبّق':showCoupon?'إخفاء حقل الكوبون':'لديك رمز كوبون؟'}</Button>:null}
    </Row>
   </Row>:null}
   {!fixedItems&&api&&review.valid&&review.currency?<Stack gap="xs">
    {showComparisons?<Row gap="xs" flexWrap="wrap" alignItems="center">
    <BasketComparison api={api} storeId={store.id} review={review} disabled={busy||locked}/>
    <BudgetPreview key={`${store.id}:${review.currency}`} api={api} storeId={store.id} review={review} disabled={busy||locked} onApply={onApplyBudget}/>
    </Row>:null}
   </Stack>:null}
   {api&&session&&signedIn?<StoreCouponRecipient key={`${String(scope)}:${store.id}`} api={api} session={session} storeId={store.id}/>:null}
   {api&&review.valid&&review.total!==null&&review.total>0&&review.currency?<>
    {showCoupon||appliedCoupon?<>
     {autoDiscount.quote?.discount&&!appliedCoupon?<Body color="muted">يمكن للكوبون الخاص أن يحل محل الخصم التلقائي.</Body>:null}
     <CouponPreview api={api} session={session} storeId={store.id} subtotalMinor={review.total} currency={review.currency} items={review.items.map(i=>({itemId:i.itemId,quantity:i.quantity}))} itemNames={Object.fromEntries(review.items.map(i=>[i.itemId,i.expected.title]))} disabled={busy||locked} onApplied={coupon=>setCouponState(coupon?{scope:couponScope,coupon}:null)}/>
    </>:null}
   </>:null}
   </Stack>
  </View>
  <Stack gap="sm">
   <Stack gap="sm" padding="sm" borderTopWidth={1} borderColor="border">
   <ItemTitle>التسليم والعنوان</ItemTitle>
   {!store.acceptingOrders?<Stack gap="xs">
    <Body role="alert" color="warning">المتجر لا يستقبل طلبات جديدة حاليًا.</Body>
    {store.pauseReason?<Body color="muted">{store.pauseReason}</Body>:null}
   </Stack>:store.scheduleEnabled&&!store.openNow?<Stack gap="xs">
    <Body role="alert" color="warning">تأكيد الطلب متاح خلال ساعات عمل المتجر فقط.</Body>
    <NextOpening instant={store.nextOpeningAt}/>
   </Stack>:null}
   {pickupBlocked?<Body role="alert" color="warning">الطلب المجاني يتطلب الاستلام من المتجر، وهو غير متاح حاليًا.</Body>:
    !effectiveMethod?<Body role="alert" color="warning">{fulfillment.deliveryReason==='disabled'
     ?'لا يمكن تأكيد الطلب الآن. الاستلام والتوصيل متوقفان.'
     :'لا يمكن تأكيد الطلب الآن. لا توجد منطقة توصيل متاحة والاستلام من المتجر متوقف.'}</Body>:
    requiresPickup?<Body color="success">هذا الطلب لا يتطلب دفعًا. الاستلام من المتجر.</Body>:null}
   {effectiveMethod==='pickup'&&!supportsDeliveryChoice&&!requiresPickup?<Body>طريقة التسليم: الاستلام من المتجر</Body>:null}
   {supportsDeliveryChoice?<Stack gap="sm" testID="checkout-handover-choice">
    <Row gap="xs" flexWrap="wrap">
     {platformDeliveryOk?<Button compact touchTarget flex={1} selected={effectiveMethod==='delivery'&&effectiveSource==='bthwani'} variant={effectiveMethod==='delivery'&&effectiveSource==='bthwani'?'tonal':'secondary'}
      disabled={busy} onPress={()=>{setHandoverMethod('delivery');setDeliverySource('bthwani')}}>كابتن بثواني</Button>:null}
     {storeDeliveryOk?<Button compact touchTarget flex={1} selected={effectiveMethod==='delivery'&&effectiveSource==='store'} variant={effectiveMethod==='delivery'&&effectiveSource==='store'?'tonal':'secondary'}
      disabled={busy||platformCollectionRequired} onPress={()=>{setHandoverMethod('delivery');setDeliverySource('store')}}>كابتن المتجر</Button>:null}
     {store.pickupEnabled?<Button compact touchTarget flex={1} aria-label="الاستلام من المتجر" selected={effectiveMethod==='pickup'} variant={effectiveMethod==='pickup'?'tonal':'secondary'}
      disabled={busy} onPress={()=>setHandoverMethod('pickup')}>استلام شخصي</Button>:null}
    </Row>
    {storeDeliveryOk&&platformCollectionRequired?<Body size="caption" color="muted">
     الدفع النقدي أو المختلط متاح حاليًا مع كابتن بثواني عند التوصيل.
    </Body>:null}
    {effectiveMethod==='delivery'?<Stack gap="sm">
     <Row justifyContent="space-between" alignItems="center" gap="sm" flexWrap="wrap">
      <Body emphasis="strong">رسوم التوصيل</Body><Body emphasis="strong">{deliveryFeeLabel}</Body>
     </Row>
     {!thresholdResult?<Body color="muted">جارٍ التحقق من شروط التوصيل…</Body>:
      'failed' in thresholdResult?<Stack gap="xs">
       <Body role="alert" color="warning">تعذّر التحقق من شروط التوصيل. يمكنك إعادة المحاولة أو اختيار الاستلام.</Body>
       <Button compact variant="secondary" onPress={thresholdReview.retry}>إعادة التحقق من شروط التوصيل</Button>
      </Stack>:thresholdPolicy&&<Stack gap="xs">
       {thresholdPolicy.requiresReview||thresholdCurrencyMismatch?<><Body role="alert" color="warning">شروط التوصيل تحتاج إلى تحديث من المتجر. اختر الاستلام أو أعد التحقق.</Body>
        <Button compact variant="secondary" onPress={thresholdReview.retry}>إعادة التحقق من شروط التوصيل</Button></>:null}
       {thresholdPolicy.minimumMinor!==null&&thresholdPolicy.currency?<Body color={belowDeliveryMinimum?'warning':'muted'}>
        الحد الأدنى للطلب مع التوصيل {displayMoney(thresholdPolicy.minimumMinor,thresholdPolicy.currency)}
       </Body>:null}
       {belowDeliveryMinimum&&thresholdPolicy.minimumMinor!==null&&thresholdPolicy.currency&&payableTotal!==null?
        <Body color="warning">أضف أصنافًا بقيمة {displayMoney(thresholdPolicy.minimumMinor-payableTotal,thresholdPolicy.currency)} لبلوغ حد التوصيل.</Body>:null}
       {belowDeliveryMinimum&&store.pickupEnabled?<Stack alignItems="flex-start"><Button compact variant="secondary" disabled={busy}
        onPress={()=>setHandoverMethod('pickup')}>اختر الاستلام من المتجر</Button></Stack>:null}
       {thresholdPolicy.freeThresholdMinor!==null&&thresholdPolicy.currency?<Body size="caption" color="muted">
        {payableTotal!==null&&payableTotal>=thresholdPolicy.freeThresholdMinor
         ?`بلغت حد التوصيل المجاني (${displayMoney(thresholdPolicy.freeThresholdMinor,thresholdPolicy.currency)}) — يُطبّق الإعفاء عند توفره.`
         :`التوصيل المجاني للطلبات من ${displayMoney(thresholdPolicy.freeThresholdMinor,thresholdPolicy.currency)} فأكثر.`}
       </Body>:null}
      </Stack>}
     {effectiveAreaId===undefined?null:!baseFeeResult?<Body color="muted">جارٍ التحقق من أجرة منطقة التوصيل…</Body>:
      'failed' in baseFeeResult?<Stack gap="xs">
       <Body role="alert" color="warning">تعذّر التحقق من أجرة المنطقة. أعد المحاولة أو اختر الاستلام.</Body>
       <Button compact variant="secondary" onPress={baseFeeReview.retry}>إعادة التحقق من الأجرة</Button>
      </Stack>:baseFee&&baseFee.baseFeeMinor!==null&&baseFee.currency?
       baseFeeCurrencyMismatch?<Stack gap="xs">
        <Body role="alert" color="warning">عملة أجرة المنطقة تختلف عن عملة الطلب. أعد التحقق أو اختر الاستلام.</Body>
        <Button compact variant="secondary" onPress={baseFeeReview.retry}>إعادة التحقق من الأجرة</Button>
       </Stack>:baseFee.baseFeeMinor>0?<Stack gap="xs">
        <Body role="alert" color="warning">الأجرة الأساسية غير معتمدة للتحصيل بعد. اختر الاستلام أو أعد التحقق من جهة تحمّل الأجرة.</Body>
        <Button compact variant="secondary" onPress={baseFeeReview.retry}>إعادة التحقق من الأجرة</Button>
       </Stack>:null:null}
     {effectiveSource===undefined?<Body role="alert" color="warning">
      جهة التوصيل المختارة لم تعد متاحة. اختر طريقة تسليم متاحة.
     </Body>:null}
     {signedIn&&(!selectedAddress||editingAddress)?<Stack gap="xs" testID="checkout-saved-addresses">
      <Row gap="sm" alignItems="center" justifyContent="space-between">
       <Body emphasis="strong">العناوين المحفوظة</Body>
       <Button compact variant="secondary" aria-label="تحديث العناوين المحفوظة" disabled={busy} onPress={onRefreshSavedAddresses}>تحديث</Button>
      </Row>
      {savedAddresses.length===0?<Body size="caption" color="muted">لا توجد عناوين محفوظة بعد.</Body>:
      <Row gap="xs" flexWrap="wrap">
       {savedAddresses.map(item=>{
        const eligible=item.serviceAreaActive&&store.serviceAreas.some(a=>a.serviceAreaId===item.serviceAreaId);
        const selected=eligible&&selectedAddress?.id===item.id;
        return <Button key={item.id} compact selected={selected} variant={selected?'primary':'secondary'}
         disabled={busy||!eligible}
         onPress={()=>{setEditingAddress(false);setSavedSelection({scope,address:item});setSelectedAreaId(item.serviceAreaId);setRecipientName(item.recipientName);setStreet({areaId:item.serviceAreaId,value:item.address});setSelectedPin(item.latitude!=null&&item.longitude!=null?
          {scope,areaId:item.serviceAreaId,address:item.address,latitude:String(item.latitude),longitude:String(item.longitude)}:undefined)}}>
         {eligible?`${item.label} (${item.serviceAreaName})${item.isDefault?' · افتراضي':''}`:`${item.label} — خارج نطاق المتجر`}
        </Button>;
       })}
      </Row>}
     </Stack>:null}
     {staleAddress?<Stack gap="xs">
      <Body role="alert" color="warning">تغيّر العنوان المحفوظ أو لم يعد متاحًا. اختر عنوانًا محدثًا أو استخدم البيانات يدويًا.</Body>
      <Button compact variant="secondary" disabled={busy} onPress={()=>setSavedSelection(undefined)}>استخدام البيانات يدويًا</Button>
     </Stack>:null}
     {selectedAddress&&!editingAddress?<Stack gap="xs">
      <Row alignItems="center" justifyContent="space-between" gap="xs" flexWrap="wrap">
       <Body emphasis="strong">عنوان التوصيل</Body>
       <Button compact variant="secondary" onPress={()=>setEditingAddress(true)}>تعديل العنوان</Button>
      </Row>
      <Body>{selectedAddress.cityName} · {selectedAddress.serviceAreaName}</Body>
      <Body color="muted">{selectedAddress.recipientName} · {selectedAddress.address}</Body>
     </Stack>:<>
     <Body emphasis="strong">منطقة التوصيل</Body>
     <Row gap="xs" flexWrap="wrap">
      {store.serviceAreas.map(area=>{
       const selected=effectiveAreaId===area.serviceAreaId;
       return <Button key={area.serviceAreaId} compact selected={selected} variant={selected?'tonal':'secondary'}
        disabled={busy} onPress={()=>{
         if(effectiveAreaId!==area.serviceAreaId){setStreet(undefined);setSavedSelection(undefined);setSelectedPin(undefined)}
         setSelectedAreaId(area.serviceAreaId);
        }}>
        {`${area.cityName} — ${area.serviceAreaName}`}
       </Button>;
      })}
     </Row>
     <Field label="اسم المستلم" aria-label="اسم المستلم" placeholder="مثال: محمد أحمد" maxLength={100} value={recipientName} disabled={busy} onChangeText={value=>{setRecipientName(value);setSavedSelection(undefined)}}/>
     <Field label="عنوان التوصيل" aria-label="عنوان التوصيل" placeholder="الشارع، الحي، المبنى أو أقرب معلم" maxLength={240} value={address} disabled={busy||effectiveAreaId===undefined} onChangeText={value=>{setSelectedPin(undefined);setSavedSelection(undefined);if(effectiveAreaId!==undefined)setStreet({areaId:effectiveAreaId,value})}}/>
     {selectedAddress&&editingAddress?<Button compact variant="secondary" onPress={()=>setEditingAddress(false)}>العودة للعنوان المحفوظ</Button>:null}
     {effectiveAreaId!==undefined?<AddressLocation key={effectiveAreaId} disabled={busy}
      expectedCity={store.serviceAreas.find(area=>area.serviceAreaId===effectiveAreaId)?.cityName}
      onApply={value=>{setSelectedPin(undefined);setSavedSelection(undefined);setStreet({areaId:effectiveAreaId,value})}}/>:null}
     {effectiveAreaId!==undefined&&trimmedAddress?<Stack gap="xs">
      <Button compact variant="secondary" disabled={busy} onPress={()=>setShowDestinationPin(value=>!value)}>
       {showDestinationPin?'إخفاء دبوس التوصيل':'تحديد دبوس التوصيل اختياريًا'}
      </Button>
      {showDestinationPin?<LocationPinPicker locationKey={JSON.stringify([scope,effectiveAreaId,trimmedAddress])}
       label="اختيار نقطة التوصيل" latitudeLabel="خط عرض التوصيل" longitudeLabel="خط طول التوصيل"
       disabled={busy||locked} latitude={pinDraft?.latitude??''} longitude={pinDraft?.longitude??''}
       onSelect={(latitude,longitude)=>{
        setSavedSelection(undefined);
        setSelectedPin(latitude||longitude?{scope,areaId:effectiveAreaId,address:trimmedAddress,latitude,longitude}:undefined);
       }}/>:null}
      {pin&&locationKey?<DestinationLocationCheck key={locationKey} point={pin} disabled={busy||locked}
       onReview={required=>setLocationReview(required?{key:locationKey,confirmed:false}:null)}
       onEdit={()=>setShowDestinationPin(true)}/>:null}
     </Stack>:null}
     </>}
    </Stack>:null}
   </Stack>:null}
   {platformDelivery&&draft.noteOwner&&draft.onWay?<Stack gap="xs">
    <Field label="ما الذي ترغب بإبلاغ الكابتن به؟ (طلب على طريقي)" value={draft.onWay.text} maxLength={600}
     disabled={busy||locked} error={onWayInvalid?'اكتب طلبًا صالحًا لا يتجاوز 300 حرف.':undefined} onChangeText={draft.setOnWay}/>
    <Body size="caption" color="muted">يصل الطلب للكابتن المكلّف. لا يشمل شراءً أو رسومًا إضافية، وقد يتعذّر تلبيته.</Body>
   </Stack>:null}
   {effectiveMethod==='pickup'&&!branches.length&&!pickupSelection?<Body size="caption" color="muted">
    مكان الاستلام · {store.name} · {store.city} — {store.address}
   </Body>:null}
   {effectiveMethod==='pickup'&&(branches.length>0||pickupSelection)?<Stack gap="sm" testID="checkout-pickup-branches">
    <Body emphasis="strong">مكان الاستلام</Body>
    {stalePickup?<Body role="alert" color="warning">تغيّر فرع الاستلام المختار. اختر موقعًا متاحًا قبل التأكيد.</Body>:null}
    <Button compact selected={!pickupSelection} disabled={busy} onPress={()=>setPickupSelection(undefined)}>
     {store.name} · {store.city} — {store.address}
    </Button>
    {branches.map(location=><Button key={location.branchId} compact disabled={busy}
     selected={pickupSelection?.branchId===location.branchId&&pickupSelection.revision===location.revision}
     onPress={()=>setPickupSelection({branchId:location.branchId,revision:location.revision})}>
     {location.name} · {location.cityName} — {location.serviceAreaName} · {location.address}
    </Button>)}
   </Stack>:null}
   </Stack>
   <Stack gap="sm" padding="sm" borderTopWidth={1} borderColor="border" testID="checkout-payment-section">
   <ItemTitle>طريقة الدفع</ItemTitle>
   {!requiresPickup&&(availableMode==='choice'||pickupChoice)?<>
    <Stack gap="xs" flexDirection={compactPaymentChoices?'row':'column'} testID="checkout-payment-options">
    {([
     ['wallet','المحفظة','المحفظة'],['cash','الدفع نقدًا عند الاستلام','كاش'],['mixed','المحفظة والنقد','مختلط']
    ] as const).map(([mode,label,shortLabel])=>{
     const selected=selectedMode===mode;
     const disabled=busy||locked||(mode!=='wallet'&&(!platformDelivery&&!pickupChoice||platformFunded));
     return <PaymentMethodChoice key={mode} label={label} shortLabel={shortLabel} compact={compactPaymentChoices} selected={selected}
      disabled={disabled} onPress={()=>choosePayment(mode)}/>;
    })}
    </Stack>
    {!selectedMode?<Body size="caption" color="muted">اختر طريقة الدفع المناسبة لك.</Body>:null}
    {platformFunded?<Body size="caption" color="muted">الخصم الممول من المنصة يتطلب الدفع بالمحفظة.</Body>:null}
    {!platformDelivery&&!pickupChoice?<Stack gap="xs">
     <Body size="caption" color="muted">{effectiveMethod==='pickup'
      ?'عند الاستلام الشخصي، المحفظة هي الطريقة المتاحة حاليًا. يتوفر النقد والمختلط عند التوصيل بكابتن بثواني وفق الاتفاقية.'
      :'يتوفر النقد والدفع المختلط حاليًا مع كابتن بثواني عند التوصيل.'}</Body>
     {platformDeliveryOk&&fulfillment.delivery&&!requiresPickup?<Stack alignItems="flex-start">
      <Button compact variant="secondary" disabled={busy||locked}
       onPress={()=>{setHandoverMethod('delivery');setDeliverySource('bthwani')}}>اختيار التوصيل بكابتن بثواني</Button>
     </Stack>:null}
    </Stack>:null}
   </>:null}
   {eligibilityScope&&(!currentAvailability?<Body color="muted">جارٍ التحقق من طريقة الدفع…</Body>:
    'failed' in currentAvailability?<Stack gap="xs">
     <Body role="alert" color="warning">تعذّر التحقق من طريقة الدفع. احتفظنا بسلتك وعنوانك.</Body>
     <Button compact variant="secondary" disabled={busy} onPress={recheckAvailability}>إعادة التحقق</Button>
    </Stack>:agreementGap?<Stack gap="xs" testID="checkout-agreement-gap">
     <Body role="alert" color="warning">ترتيب الدفع لهذا المتجر غير متاح حاليًا بهذه العملة. احتفظنا بسلتك وعنوانك.</Body>
     <Button compact variant="secondary" disabled={busy} onPress={recheckAvailability}>إعادة التحقق</Button>
    </Stack>:mixedRequired?<Stack gap="sm" testID="checkout-mixed-payment">
     {availableMode!=='choice'?<Body emphasis="strong">الدفع بالمحفظة والنقد</Body>:null}
     {!pickupChoice&&(!effectiveSource||effectiveSource!=='bthwani'||effectiveMethod!=='delivery')?
      <Stack gap="xs"><Body role="alert" color="warning">اختر التوصيل بكابتن بثواني لإكمال الدفع.</Body>
       {platformDeliveryOk?<Button compact variant="secondary" disabled={busy||locked}
        onPress={()=>{setHandoverMethod('delivery');setDeliverySource('bthwani')}}>اختيار كابتن بثواني</Button>:null}
      </Stack>:<>
      <Field label="المبلغ من المحفظة" aria-label="المبلغ من المحفظة" keyboardType="decimal-pad"
       value={walletInput} disabled={busy||locked} onChangeText={value=>{setWalletInput(value);setCashSelection(null);setConfirmedCash(null)}}/>
      {validWalletShare&&walletMinor!==null&&payableTotal!==null&&review.currency?<Stack gap="xs" padding="sm" background="tint" radius="control">
       <Row justifyContent="space-between" gap="sm"><Body size="caption" color="muted">من المحفظة</Body><Body size="caption" emphasis="strong">{displayMoney(walletMinor,review.currency)}</Body></Row>
       <Row justifyContent="space-between" gap="sm"><Body size="caption" color="muted">{pickupChoice?'للمتجر عند الاستلام':'للكابتن عند الاستلام'}</Body><Body size="caption" emphasis="strong">{displayMoney(payableTotal-walletMinor,review.currency)}</Body></Row>
       <Button compact variant={!!selectionScope&&cashSelection===selectionScope?'tonal':'secondary'} selected={!!selectionScope&&cashSelection===selectionScope}
        disabled={busy||locked||!selectionScope} onPress={()=>{setQualification(undefined);setConfirmedCash(null);setCashSelection(selectionScope)}}>
        {!!selectionScope&&cashSelection===selectionScope?'تم اعتماد تقسيم الدفع ✓':'اعتماد تقسيم الدفع'}</Button>
      </Stack>:<Body size="caption" color="muted">أدخل مبلغًا أكبر من صفر وأقل من إجمالي الطلب.</Body>}
     </>}
    </Stack>:cashRequired?<Stack gap="sm" testID="checkout-payment-choice">
     {selectionScope?<>{(availableMode!=='choice'&&!pickupChoice)||cashSelection!==selectionScope?<Button compact selected={cashSelection===selectionScope} variant={cashSelection===selectionScope?'primary':'secondary'}
      disabled={busy||locked} onPress={()=>{
       if(cashSelection!==selectionScope){setQualification(undefined);setConfirmedCash(null)}
       setCashSelection(selectionScope);
      }}>الدفع نقدًا عند الاستلام</Button>:null}
      <Body color="muted">{effectiveMethod==='pickup'?'ادفع المبلغ للمتجر عند استلام الطلب.':'سلّم المبلغ للكابتن عند استلام الطلب.'}</Body></>:
      <Stack gap="xs">
       <Body role="alert" color="warning">{platformDeliveryOk?'الدفع النقدي متاح مع كابتن بثواني فقط.':'الدفع النقدي غير متاح مع توصيل المتجر حاليًا.'}</Body>
       {platformDeliveryOk?<Button compact variant="secondary" disabled={busy||locked}
        onPress={()=>{setHandoverMethod('delivery');setDeliverySource('bthwani')}}>اختيار كابتن بثواني</Button>:null}
      </Stack>}
    </Stack>:!requiresPickup&&selectedMode==='wallet'?
     (availableMode==='choice'||pickupChoice)?null:<Stack gap="xs" padding="sm" background="tint" borderWidth={1} borderColor="accent" radius="card">
      <Row alignItems="center" justifyContent="space-between" gap="sm">
       <Stack gap="xs" flex={1}>
        <Body emphasis="strong" color="accent">المحفظة</Body>
        <Body size="caption" color="muted">يُحجز المبلغ بعد تأكيد الطلب</Body>
       </Stack>
       <Feather name="check-circle" size={20} color={theme.accent} accessible={false}/>
      </Row>
      <Body size="caption" color="muted">هذا المتجر يقبل الدفع بالمحفظة فقط حاليًا.</Body>
      {api&&session&&scope&&review.currency&&payableTotal!==null?
       <CheckoutWalletNotice key={`${scope}:${review.currency}`} client={api} session={session}
        currency={review.currency} amount={payableTotal}/>:null}
     </Stack>:null)}
   {api&&session&&scope&&review.currency&&payableTotal!==null&&currentAvailability&&
    'state' in currentAvailability&&
    ((selectedMode==='wallet'&&(availableMode==='choice'||pickupChoice))||mixedRequired)?
    <CheckoutWalletNotice key={`${scope}:${review.currency}`} client={api} session={session}
     currency={review.currency} amount={mixedRequired&&validWalletShare&&walletMinor!==null?walletMinor:payableTotal}/>:null}
   </Stack>
   {cashSelected?<Stack gap="xs" testID="checkout-cash-confirmation">
    {!currentQualification?<Body size="caption" role="status" color="muted">جارٍ التحقق من متطلبات تأكيد الدفع النقدي…</Body>:
     'failed' in currentQualification?<>
      <Body size="caption" role="alert" color="warning">تعذّر التحقق من متطلبات التأكيد.</Body>
      <Stack alignItems="flex-start"><Button compact variant="secondary" disabled={busy} onPress={()=>{setQualification(undefined);setQualificationRetry(n=>n+1)}}>إعادة التحقق</Button></Stack>
     </>:needsCashConfirmation?(cashConfirmed?<Body size="caption" role="status" color="success">✓ تم تأكيد الدفع النقدي لهذا الطلب.</Body>:<>
      <Body size="caption" color="muted">{effectiveMethod==='pickup'?'أكّد المبلغ النقدي المستحق للمتجر عند الاستلام.':'أكّد المبلغ النقدي المستحق للكابتن عند الاستلام.'}</Body>
      <Stack alignItems="flex-start"><Button compact variant="secondary" disabled={busy||locked||!review.valid||(effectiveMethod==='delivery'&&(!deliveryValid||staleAddress))} onPress={()=>setConfirmedCash(confirmationKey)}>أؤكد الدفع النقدي</Button></Stack>
     </>):null}
   </Stack>:null}
   <Stack gap="sm" padding={compactInvoice&&!showInvoiceDetails?'xs':'sm'}
    background={compactInvoice&&!showInvoiceDetails?'surface':'tint'} radius="card">
   {compactInvoice?<Row alignItems="center" justifyContent="space-between" gap="sm">
    <Button compact variant="ghost" expanded={showInvoiceDetails}
     onPress={()=>setShowInvoiceDetails(value=>!value)}>{showInvoiceDetails?'إخفاء الفاتورة':'تفاصيل الفاتورة'}</Button>
   </Row>:<ItemTitle>ملخص الفاتورة</ItemTitle>}
   {(!compactInvoice||showInvoiceDetails)&&<>
   {review.valid&&review.total!==null?<ReviewedTotal label={amountLabel} total={payableTotal??review.total} currency={review.currency}/>:<Body role="alert" color="warning">راجع كميات السلة والعروض قبل التأكيد.</Body>}
   {review.valid&&review.total!==null&&review.currency&&payableTotal!==null?<Stack gap="xs" testID="checkout-price-summary">
    <Row justifyContent="space-between"><Body color="muted">الأصناف قبل الخصم</Body><Body>{displayMoney(review.total,review.currency)}</Body></Row>
    {review.total>payableTotal?<Row justifyContent="space-between"><Body color="success">الخصم</Body>
     <Body color="success">{displayMoney(review.total-payableTotal,review.currency)}</Body></Row>:null}
    <Row justifyContent="space-between"><Body color="muted">التسليم</Body>
     <Body>{effectiveMethod==='pickup'?'استلام من المتجر':effectiveMethod==='delivery'?
      (effectiveSource==='bthwani'?'كابتن بثواني':effectiveSource==='store'?'كابتن المتجر':'لم يُحدد بعد'):'لم يُحدد بعد'}</Body></Row>
    {effectiveMethod==='delivery'?<Row justifyContent="space-between" gap="sm" flexWrap="wrap">
     <Body color="muted">رسوم التوصيل</Body><Body>{deliveryFeeLabel}</Body></Row>:null}
   </Stack>:null}
   </>}
   </Stack>
   {signedIn&&review.valid?<StorePolicyReview review={policies}/>:null}
   {signedIn?(!setInvoiceFooter?<Stack gap="xs">
    {checkoutDisabled&&checkoutHint?<Row alignItems="center" justifyContent="space-between" gap="xs" flexWrap="wrap">
     <Stack flex={1}><Body role="status" color="muted">{checkoutHint}</Body></Stack>
     {checkoutFix?<Button compact variant="secondary" onPress={checkoutFix.onPress}>{checkoutFix.label}</Button>:null}
    </Row>:null}
    <CheckoutConfirmButton disabled={checkoutDisabled} onPress={submit} label={confirmLabel}/>
   </Stack>:null):<Body>سجّل الدخول لإتمام الطلب.</Body>}
  </Stack>
  {fixedItems?null:confirmClear?<Stack padding="md" radius="control" background="dangerSurface" gap="sm">
   <Body color="danger">سيؤدي إفراغ السلة إلى إزالة جميع الأصناف المختارة لهذا المتجر.</Body>
   <Button variant="danger" disabled={busy||locked} onPress={()=>{setConfirmClear(false);onClear()}}>تأكيد إفراغ السلة</Button>
   <Button variant="secondary" disabled={busy} onPress={()=>setConfirmClear(false)}>رجوع</Button>
  </Stack>:null}
 </Stack>;
}
