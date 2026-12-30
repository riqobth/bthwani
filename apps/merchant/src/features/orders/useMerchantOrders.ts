import {
ServiceError,
type productClient as merchantClient,
type Order,
type OrderPageFilter,
type OrderTransitionInput,
type ReturnInspectionInput,
type Session,
type Store,
type StoreAvailability,
} from "@bthwani/api-client";
import { useState } from "react";
import {dispatchRecoveryStep,type CaptainDispatchIntent} from './dispatch-recovery';
import {matchesReturnInspection} from "./return-recovery";

type Client = ReturnType<typeof merchantClient>;
type OrderWorkspaceOptions = {
  client: Client | null;
  session: Session | null;
  selected: Store | null;
  busy: boolean;
  logoutPending: boolean;
  isCurrentScope: () => boolean;
  setBusy: (value: boolean) => void;
  setError: (value: string) => void;
  setNotice: (value: string) => void;
  setAvailability: (value: StoreAvailability) => void;
  invalidateAvailability: () => void;
  clearStockDetail: () => void;
  explain: (error: unknown) => string;
  readOrderStock: (
    api: Client,
    session: Session,
    storeId: number,
  ) => Promise<void>;
  onOrderChanged: () => void;
};
export function useMerchantOrders({
  client,
  session,
  selected,
  busy,
  logoutPending,
  isCurrentScope,
  setBusy: updateBusy,
  setError: updateError,
  setNotice: updateNotice,
  setAvailability: updateAvailability,
  invalidateAvailability: invalidateCurrentAvailability,
  clearStockDetail,
  explain,
  readOrderStock,
  onOrderChanged: updateOrderSummary,
}: OrderWorkspaceOptions) {
  const [orders, updateOrders] = useState<Order[] | null | "unavailable">(null);
  const setOrders: typeof updateOrders = value => {if (isCurrentScope()) updateOrders(value);};
  const setBusy = (value: boolean) => {if (isCurrentScope()) updateBusy(value);};
  const setError = (value: string) => {if (isCurrentScope()) updateError(value);};
  const setNotice = (value: string) => {if (isCurrentScope()) updateNotice(value);};
  const setAvailability = (value: StoreAvailability) => {if (isCurrentScope()) updateAvailability(value);};
  const invalidateAvailability = () => {if (isCurrentScope()) invalidateCurrentAvailability();};
  const onOrderChanged = () => {if (isCurrentScope()) updateOrderSummary();};
  function denyAccess(error: unknown) {
    if (!isCurrentScope() || !(error instanceof ServiceError) ||
        ![401, 403, 404].includes(error.status)) return false;
    updateError(explain(error));
    return true;
  }
  const [orderFilter, setOrderFilter] = useState<OrderPageFilter>("all");
  const [orderLookup, setOrderLookup] = useState<number | null>(null);
  const [conversationLookup,setConversationLookup]=useState<number|null>(null);
  const [orderCutoffs, setOrderCutoffs] = useState<number[]>([]);
  const [moreOrders, setMoreOrders] = useState(false);
  function resetOrders() {
    updateOrders(null);
    setOrderFilter("all");
    setOrderLookup(null);
    setConversationLookup(null);
    setOrderCutoffs([]);
    setMoreOrders(false);
  }
  function applyOrderPage(page: Awaited<ReturnType<Client["storeOrderPage"]>> | null) {
    updateOrders(page?.items ?? "unavailable");
    setMoreOrders(page?.more ?? false);
  }
  async function fetchOrderPage(
    api: ReturnType<typeof merchantClient>,
    s: Session,
    storeId: number,
    filter: OrderPageFilter,
    cutoffs: number[],
    lookup: number | null,
  ) {
    if (lookup === null)
      return api.storeOrderPage(s, storeId, filter, cutoffs.at(-1));
    const order = await api.storeOrderByID(s, storeId, lookup);
    return { items: order ? [order] : [], more: false };
  }
  async function readOrderPage(
    api: ReturnType<typeof merchantClient>,
    s: Session,
    storeId: number,
    filter = orderFilter,
    cutoffs = orderCutoffs,
    lookup = orderLookup,
  ) {
    if (!isCurrentScope()) return [];
    const page = await fetchOrderPage(api, s, storeId, filter, cutoffs, lookup);
    if (!isCurrentScope()) return [];
    applyOrderPage(page);
    return page.items;
  }
  async function readOrderBoard(
    api: ReturnType<typeof merchantClient>,
    s: Session,
    storeId: number,
    filter = orderFilter,
    cutoffs = orderCutoffs,
    lookup = orderLookup,
  ) {
    if (!isCurrentScope()) return [];
    const [page, methods] = await Promise.allSettled([
      fetchOrderPage(api, s, storeId, filter, cutoffs, lookup),
      api.storeAvailability(s, storeId),
    ]);
    if (!isCurrentScope()) return [];
    for (const result of [page, methods]) {
      if (result.status === 'rejected' && result.reason instanceof ServiceError &&
          [401, 403, 404].includes(result.reason.status)) throw result.reason;
    }
    if (methods.status === "fulfilled") setAvailability(methods.value);
    else invalidateAvailability();
    if (page.status === "rejected") throw page.reason;
    applyOrderPage(page.value);
    return page.value.items;
  }
  async function refreshOrders(
    filter = orderFilter,
    cutoffs = orderCutoffs,
    includeMethods = true,
    lookup = orderLookup,
    openConversation = false,
  ) {
    if (!client || !session || !selected || busy || logoutPending || !isCurrentScope()) return;
    setBusy(true);
    setError("");
    setNotice("");
    clearStockDetail();
    setOrderFilter(filter);
    setOrderCutoffs(cutoffs);
    setOrderLookup(lookup);
    setConversationLookup(openConversation?lookup:null);
    const samePage = filter === orderFilter && cutoffs === orderCutoffs && lookup === orderLookup;
    if (!samePage || !Array.isArray(orders)) setOrders("unavailable");
    setMoreOrders(false);
    try {
      if (includeMethods)
        await readOrderBoard(
          client,
          session,
          selected.id,
          filter,
          cutoffs,
          lookup,
        );
      else
        await readOrderPage(
          client,
          session,
          selected.id,
          filter,
          cutoffs,
          lookup,
        );
    } catch (e) {
      setOrders("unavailable");
      if (isCurrentScope() && e instanceof ServiceError && [401, 403, 404].includes(e.status))
        updateError(explain(e));
    } finally {
      setBusy(false);
    }
  }
  // A resolved item can leave the filtered page. Only an exact owned
  // order read can establish the outcome of a command whose reply was lost.
  async function recoverOrder(
    api: ReturnType<typeof merchantClient>,
    s: Session,
    storeId: number,
    orderId: number,
    refreshBoard = false,
  ) {
    if (!isCurrentScope()) return undefined;
    const refresh = refreshBoard ? readOrderBoard : readOrderPage;
    if (orderLookup === orderId)
      return (await refresh(api, s, storeId))[0];
    const [order, board] = await Promise.allSettled([
      api.storeOrderByID(s, storeId, orderId),
      refresh(api, s, storeId),
    ]);
    if (board.status === 'rejected' && board.reason instanceof ServiceError &&
        [401, 403, 404].includes(board.reason.status)) throw board.reason;
    if (order.status === "rejected") throw order.reason;
    return order.value ?? undefined;
  }
  async function refreshFollowUp(
    api: ReturnType<typeof merchantClient>,
    s: Session,
    storeId: number,
  ) {
    if (orderLookup !== null || orderFilter !== "follow_up") return;
    try {
      await readOrderPage(api, s, storeId);
    } catch (error) {
      if (denyAccess(error)) return;
      setOrders("unavailable");
    }
  }
  async function acknowledgeReview(orderId: number) {
    if (!client || !session || !selected || busy || logoutPending || !isCurrentScope()) return;
    const storeId = selected.id;
    setBusy(true);
    setError("");
    setNotice("");
    try {
      const review = await client.acknowledgeAfterDeliveryReview(
        session,
        storeId,
        orderId,
      );
      if (!isCurrentScope()) return;
      setOrders((rows) =>
        Array.isArray(rows)
          ? rows.map((row) =>
              row.id === orderId
                ? { ...row, afterDeliveryReview: review }
                : row,
            )
          : rows,
      );
      setNotice("أكّدت استلام البلاغ دون تغيير الطلب أو الدفع.");
      await refreshFollowUp(client, session, storeId);
    } catch (error) {
      if (!isCurrentScope()) return;
      if (denyAccess(error)) return;
      setOrders("unavailable");
      try {
        const current = await recoverOrder(
          client,
          session,
          storeId,
          orderId,
        );
        if (current?.afterDeliveryReview?.acknowledgedAt)
          setNotice("تم التحقق من استلام البلاغ.");
        else
          setError("تعذّر تأكيد استلام البلاغ. راجع الطلب قبل المحاولة مجددًا.");
      } catch (error) {
        if (denyAccess(error)) return;
        setError("تعذّر التحقق من البلاغ. حدّث الطلبات قبل المحاولة مجددًا.");
      }
    } finally {
      onOrderChanged();
      setBusy(false);
    }
  }
  async function recordReturn(
    orderId: number,
    itemId: number,
    input: ReturnInspectionInput,
  ) {
    if (!client || !session || !selected || busy || logoutPending || !isCurrentScope()) return;
    const storeId = selected.id;
    setBusy(true);
    setError("");
    setNotice("");
    try {
      const saved = await client.recordReturnInspection(
        session,
        storeId,
        orderId,
        itemId,
        input,
      );
      if (!isCurrentScope()) return;
      setOrders((rows) =>
        Array.isArray(rows)
          ? rows.map((row) =>
              row.id === orderId
                ? {
                    ...row,
                    returnedItems: [
                      ...(row.returnedItems ?? []).filter(
                        (item) => item.itemId !== itemId,
                      ),
                      saved,
                    ],
                  }
                : row,
            )
          : rows,
      );
      setNotice(
        input.action === "receive"
          ? "تم تسجيل استلام المرتجع."
          : "تم تسجيل نتيجة الفحص.",
      );
      await refreshFollowUp(client, session, storeId);
    } catch (error) {
      if (!isCurrentScope()) return;
      if (denyAccess(error)) return;
      setOrders("unavailable");
      try {
        const current = await recoverOrder(
          client,
          session,
          storeId,
          orderId,
        );
        if (matchesReturnInspection(current ?? undefined, itemId, input))
          setNotice("تم التحقق من السجل بعد إعادة القراءة.");
        else
          setError("تعذّر تأكيد الإجراء. راجع حالة المرتجع قبل المحاولة مجددًا.");
      } catch (error) {
        if (denyAccess(error)) return;
        setError("تعذّر التحقق من سجل المرتجع. حدّث الطلبات قبل المحاولة.");
      }
    } finally {
      onOrderChanged();
      setBusy(false);
    }
  }
  async function dispatchCaptain(orderId:number,intent:CaptainDispatchIntent):Promise<boolean>{
    if(!client||!session||!selected||busy||logoutPending||!isCurrentScope())return false;
    const storeId=selected.id;
    const send=()=>intent.kind==='target'
      ?client.offerOrderToBthwaniCaptain(session,storeId,orderId,{revision:intent.revision,captainPersonId:intent.captainId})
      :client.reofferOrderAutomatic(session,storeId,orderId,{revision:intent.revision});
    setBusy(true);setError('');setNotice('');
    try{
      await send();
      if(!isCurrentScope())return false;
      try{await readOrderPage(client,session,storeId)}catch(error){
        if(denyAccess(error))return true;
        setOrders('unavailable');
      }
      setNotice(intent.kind==='target'?'تم إرسال عرض الكابتن.':'تمت إعادة الطلب للتوزيع التلقائي.');
      return true;
    }catch(error){
      if(!isCurrentScope())return false;
      if(denyAccess(error))return false;
      try{
        const current=await recoverOrder(client,session,storeId,orderId);
        if(!isCurrentScope())return false;
        if(dispatchRecoveryStep(current,intent)==='replay'){
          // The owning SQL function checks the original actor and intent.
          // A different command receives a conflict without changing state.
          try{
            await send();
            if(!isCurrentScope())return false;
            setNotice('تم التحقق من عرض التوزيع بعد إعادة القراءة.');
            return true;
          }catch(error){
            if(denyAccess(error))return false;
            setError('تغيّر الطلب أو تعذّر تأكيد العرض. حدّث الطلب وراجعه قبل المحاولة.');
            return false;
          }
        }
        if(!current)setOrders('unavailable');
        setError(current?'راجع حالة الطلب المحدّثة قبل إرسال عرض جديد.':'تعذّر التحقق من الطلب. حدّث الطلبات قبل المحاولة.');
      }catch(error){
        if(denyAccess(error))return false;
        setOrders('unavailable');
        setError('لم يتأكد الرد. حدّث الطلبات للتحقق قبل المحاولة.');
      }
      return false;
    }finally{
      onOrderChanged();
      setBusy(false);
    }
  }
  async function transitionStoreOrder(
    orderId: number,
    input: OrderTransitionInput,
  ) {
    if (!client || !session || !selected || busy || logoutPending || !isCurrentScope()) return;
    const storeId = selected.id;
    setBusy(true);
    setError("");
    setNotice("");
    clearStockDetail();
    try {
      const saved = await client.transitionStoreOrder(
        session,
        storeId,
        orderId,
        input,
      );
      if (!isCurrentScope()) return;
      const leavesFilter = orderLookup === null && (
        (orderFilter === "pending" && saved.status !== "pending") ||
        (orderFilter === "active" && ["completed", "cancelled", "rejected"].includes(saved.status))
      );
      setOrders((rows) =>
        Array.isArray(rows)
          ? rows.flatMap((row) => row.id !== saved.id ? [row] : leavesFilter ? [] : [saved])
          : rows,
      );
      if (leavesFilter) {
        try {
          await readOrderPage(client, session, storeId);
        } catch (error) {
          if (denyAccess(error)) return;
          setOrders("unavailable");
        }
      }
      setNotice(input.action === "replace_expired_lots"
        ? "تم استبدال الدفعات المحجوزة المنتهية."
        : "تم تحديث حالة الطلب.");
    } catch (e) {
      if (!isCurrentScope()) return;
      if (denyAccess(e)) return;
      setOrders("unavailable");
      try {
        // A rejected or lost reply may leave an obsolete revision on screen.
        // Only read the current Store board; never repeat the write.
        const canConfirm = input.action === "accept" || input.action === "reject" || input.action === "reoffer";
        if (!canConfirm) await readOrderBoard(client, session, storeId);
        const current = canConfirm
          ? await recoverOrder(client, session, storeId, orderId, true)
          : undefined;
        if (current && current.revision !== input.revision &&
          ((input.action === "accept" && current.status === "accepted") ||
           (input.action === "reject" && current.status === "rejected"))) {
          setNotice("تم التحقق من حالة الطلب بعد إعادة القراءة.");
        } else if (
          input.action === "reoffer" &&
          current?.deliveryStatus === "offered" &&
          current.revision !== input.revision
        ) {
          setNotice("المهمة معروضة مجددًا. بانتظار قبول كابتن.");
        } else {
          setError(
            e instanceof ServiceError && e.status === 409
              ? input.action === "replace_expired_lots"
                ? "تعذّر الاستبدال. راجع حالة الطلب وتوفر دفعات صالحة في الموقع نفسه."
                : "تغيّرت حالة الطلب أو تعذّر تسليم دفعاته. راجع الطلب والدفعات المحجوزة."
              : "لم يتأكد الرد على الإجراء. راجع حالة الطلب المحدّثة قبل تكراره.",
          );
        }
      } catch (readError) {
        if (!isCurrentScope()) return;
        if (denyAccess(readError)) return;
        setError("لم يتأكد الرد على الإجراء. حدّث الطلبات للتحقق قبل تكراره.");
      }
    } finally {
      // A lost response may still have changed the store-wide counts.
      onOrderChanged();
      // A rejected order can release stock even when its response was lost.
      // Never retry the write or leave a previous quantity editable on read failure.
      if (input.action === "reject" && isCurrentScope())
        await readOrderStock(client, session, storeId);
      setBusy(false);
    }
  }
  return {
    orders,
    applyOrderPage,
    orderFilter,
    orderLookup,
    conversationLookup,
    orderCutoffs,
    moreOrders,
    resetOrders,
    refreshOrders,
    acknowledgeReview,
    recordReturn,
    transitionStoreOrder,
    dispatchCaptain,
  };
}
