import { ServiceError, type StorePolicyRevisions, type MeasuredQuantity, type ReviewedCheckout, type Session, type VariableOffer } from '@bthwani/api-client';
import type { Client, Commit } from '@bthwani/ui/delivery-board';
import {useDeviceActionVerification} from '@bthwani/ui/device-action';
import { confirmationFeedback } from '@bthwani/ui/feedback';
import { router } from 'expo-router';
import { useEffect, useState } from 'react';
import { retireReviewedCart, type Cart } from '../cart/cart';
import { recordRecoveredReviewOutcome, recordReviewOutcome, type BasketReviewFlow } from './basket-review-flow';
import { closeAndReadCheckout } from './close-checkout';
import type { MeasuredPickup } from '../stores/measured-pickup';
import type { CustomerPage } from '../home/CustomerNavigation';

export function measuredCheckoutBody(
 storeId: number,
 offer: VariableOffer,
 measurement: MeasuredQuantity,
 pickup: MeasuredPickup,
 requestId: string,
 storePolicyRevisions:StorePolicyRevisions,
): ReviewedCheckout {
 return {
  storeId,
  requestId,
  storePolicyRevisions,
  expectedTotalMinor: measurement.amountMinor,
  items: [{
   itemId: offer.itemId,
   quantity: 1,
   expected: {
    title: offer.title,
    unit: `${measurement.requestedBase} ${measurement.baseUnit}`,
    priceMinor: measurement.amountMinor,
    currency: measurement.currency,
   },
   measuredQuantity: measurement,
  }],
  handoverMethod: 'pickup',
  ...(pickup.type === 'branch'
   ? { pickupSelection: { branchId: pickup.location.branchId, revision: pickup.location.revision } }
   : { centralPickup: { name: pickup.name, city: pickup.city, address: pickup.address } }),
 };
}

type JourneyList = Awaited<ReturnType<Client['checkoutJourneyHistory']>>;

type Options = {
 scope: string | undefined;
 owner: string | undefined;
 shop: string | undefined;
 page: CustomerPage;
 canCheckout: boolean;
 pending: ReviewedCheckout[];
 commit: Commit;
 reviewFlow: BasketReviewFlow | undefined;
 setReviewFlow: React.Dispatch<React.SetStateAction<BasketReviewFlow | undefined>>;
 journey: Awaited<ReturnType<Client['checkoutJourney']>>;
 previousJourneys: JourneyList;
 updateCart: (id: number, update: (current: Cart) => Cart) => boolean;
 onRefresh: () => void;
};

export function useStoreCheckout({
 scope, owner, shop, page, canCheckout, pending, commit,
 reviewFlow, setReviewFlow, journey, previousJourneys, updateCart, onRefresh,
}: Options) {
 const verifyDeviceAction=useDeviceActionVerification();
 const [recentReceipt, setRecentReceipt] = useState<{ scope: string; id: number }>();
 const confirmed = recentReceipt?.scope === scope ? recentReceipt : undefined;
 const [recoveryView, setRecoveryView] = useState<{ scope: string; requestId: string | null }>();
 const [measuredRecovery, setMeasuredRecovery] = useState<{ scope: string; body: ReviewedCheckout }>();
 const activeAttempts = scope ? pending : [];
 const recovery = recoveryView?.scope === scope ? recoveryView : undefined;
 // A saved attempt owns its Store, not the rest of the Customer workspace.
 const savedRetry = shop !== undefined
  ? activeAttempts.find(attempt => String(attempt.storeId) === shop)
  : page !== 'home'
   ? undefined
   : recovery
    ? activeAttempts.find(attempt => attempt.requestId === recovery.requestId)
    : activeAttempts[0];
 const localRetry = shop === undefined && page === 'home' && measuredRecovery?.scope === scope &&
  recovery?.requestId === measuredRecovery?.body.requestId ? measuredRecovery?.body : undefined;
 const retry = savedRetry ?? localRetry;
 const localOnly = !!localRetry && !savedRetry;

 const [closeConfirmation, setCloseConfirmation] = useState<{ scope: string; requestId: string }>();
 const confirmClose = !!scope && !!retry && closeConfirmation?.scope === scope && closeConfirmation.requestId === retry.requestId;
 const [blockedReview, setBlockedReview] = useState<{ scope: string; requestId: string }>();
 const recoveryBlocked = blockedReview?.scope === scope && blockedReview?.requestId === retry?.requestId;

 useEffect(() => {
  setRecentReceipt(value => (value?.scope === owner ? value : undefined));
 }, [owner]);

 // biome-ignore lint/correctness/useExhaustiveDependencies: the owner is the boundary of recovery navigation.
 useEffect(() => {
  setRecoveryView(undefined);
  setMeasuredRecovery(undefined);
  setBlockedReview(undefined);
 }, [owner]);

 // biome-ignore lint/correctness/useExhaustiveDependencies: changing account or checkout revokes a previous close confirmation.
 useEffect(() => setCloseConfirmation(undefined), [scope, retry?.requestId]);

 function showRecovery(requestId: string | null) {
  if (!scope || !canCheckout) return;
  setCloseConfirmation(undefined);
  setRecoveryView({ scope, requestId });
  router.replace('/');
 }

 async function finishCheckout(
  client: Client,
  session: Session,
  reviewed: ReviewedCheckout,
  orderId: number,
  closeAttempt = true,
  recovered = false,
 ) {
  if (!scope) return `تم تسجيل الطلب رقم ${orderId}. راجع طلباتك.`;
  setMeasuredRecovery(undefined);
  confirmationFeedback();
  setRecentReceipt({ scope, id: orderId });
  setReviewFlow(current => recovered
   ? recordRecoveredReviewOutcome(current, scope, reviewed.requestId, reviewed.storeId, orderId,
     [...(journey ? [journey] : []), ...previousJourneys])
   : recordReviewOutcome(current, scope, reviewed.storeId, orderId));
  let changedCart = false;
  const retiredCart = updateCart(reviewed.storeId, current => {
   if (reviewed.items.some(item => item.measuredQuantity)) return current;
   const next = retireReviewedCart(current, reviewed.items);
   changedCart = next === current && Object.keys(current).length > 0;
   return next;
  });
  router.replace('/');
  onRefresh();
  const confirmedText = `تم تسجيل الطلب رقم ${orderId} • راجع تفاصيله في طلباتي.`;
  if (!retiredCart) return `${confirmedText} لم يتأكد حذف مسودة السلة من هذا الجهاز؛ أبقينا محاولة الاسترجاع.`;
  if (closeAttempt) {
   try { await client.closeCheckoutAttempt(session, reviewed.requestId); }
   catch { return `${confirmedText} إذا بقيت المحاولة المحفوظة، استعلم عن نتيجتها قبل المتابعة.`; }
  }
  return changedCart ? `${confirmedText} أبقينا السلة المعدّلة؛ راجعها قبل أي طلب جديد.` : confirmedText;
 }

 function reserve(body: ReviewedCheckout, reconcile = false) {
  if (!scope || !canCheckout) return;
  commit(async (client, session) => {
   if(!reconcile&&!await verifyDeviceAction())
    return 'لم يكتمل تحقق الجهاز. لم يُرسل الطلب.';
   // Persist before sending a reservation. No automatic write on restart.
   const journeyId = reviewFlow?.owner === scope && reviewFlow.selectedStore === body.storeId ? reviewFlow.journeyId : undefined;
   const reviewed = reconcile ? body : await client.saveCheckoutAttempt(session, body, journeyId);
   const existing = reconcile ? await client.checkoutReceipt(session, reviewed) : null;
   let saved = existing;
   if (!saved) {
    if(reconcile&&!await verifyDeviceAction())
     return 'لم يكتمل تحقق الجهاز. لم تُعد محاولة الدفع.';
    try { saved = await client.checkout(session, reviewed); }
    catch (error) {
     if (reconcile && error instanceof ServiceError && error.status === 409) {
      setBlockedReview({ scope, requestId: reviewed.requestId });
     }
     // Closing shares the server's order lock. Another submission may have
     // committed while this one was rejected, so read the receipt after closing.
     if (!reconcile && error instanceof ServiceError && [400, 404, 409].includes(error.status)) {
      const outcome = await closeAndReadCheckout(
        () => client.closeCheckoutAttempt(session, reviewed.requestId),
        () => client.checkoutReceipt(session, reviewed),
      ).catch(() => { throw new ServiceError(503); });
      if (!outcome.verified) {
       onRefresh();
       return 'أُنهِيت المحاولة وتعذّر التحقق من الطلب. راجع طلباتك قبل شراء السلة مجددًا.';
      }
      if (outcome.receipt) return finishCheckout(client, session, reviewed, outcome.receipt.id, false, true);
      onRefresh();
     }
     throw error;
    }
   }
   return finishCheckout(client, session, reviewed, saved.id, true, reconcile);
  }, 'تعذّر إتمام الطلب بالشروط الحالية. راجع السلة وطريقة الاستلام قبل التأكيد.');
 }

 return {
  activeAttempts,
  confirmed,
  measuredRecovery,
  setMeasuredRecovery,
  recovery,
  setRecoveryView,
  retry,
  localOnly,
  confirmClose,
  setCloseConfirmation,
  recoveryBlocked,
  setBlockedReview,
  showRecovery,
  finishCheckout,
  reserve,
 };
}
