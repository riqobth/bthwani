import { ServiceError, type CatalogItem, type productClient, type Session, type Store, type UpdateCatalogItemInput } from '@bthwani/api-client';
import { useRef, type Dispatch, type SetStateAction } from 'react';
import { createMerchantInventoryActions } from '../inventory/merchant-inventory-actions';
import type { StockInspection } from '../inventory/contracts';
import type { OfferUpdateOutcome } from './offers/OfferEditForm';

type Client = ReturnType<typeof productClient>;
type Options = {
  client: Client | null;
  session: Session | null;
  selected: Store | null;
  busy: boolean;
  logoutPending: boolean;
  isCurrentScope: () => boolean;
  isWeb: boolean;
  nativeApi: string | undefined;
  nativeIdentity: string | undefined;
  setBusy: (value: boolean) => void;
  setError: (value: string) => void;
  setNotice: (value: string) => void;
  setItems: (items: CatalogItem[] | null) => void;
  stockDetail: StockInspection | null;
  setStockDetail: Dispatch<SetStateAction<StockInspection | null>>;
  explain: (error: unknown) => string;
};
export function useMerchantCatalog({
  client,
  session,
  selected,
  busy,
  logoutPending,
  isCurrentScope,
  isWeb,
  nativeApi,
  nativeIdentity,
  setBusy: updateBusy,
  setError: updateError,
  setNotice: updateNotice,
  setItems: updateItems,
  stockDetail,
  setStockDetail: updateStockDetail,
  explain,
}: Options) {
  // A response belongs to the store and session that started it, even if the
  // user has since selected another store or returned to the original one.
  const setBusy = (value: boolean) => { if (isCurrentScope()) updateBusy(value); };
  const setError = (value: string) => { if (isCurrentScope()) updateError(value); };
  const setNotice = (value: string) => { if (isCurrentScope()) updateNotice(value); };
  const setItems = (value: CatalogItem[] | null) => { if (isCurrentScope()) updateItems(value); };
  const setStockDetail: typeof updateStockDetail = value => { if (isCurrentScope()) updateStockDetail(value); };
  const explainCurrent = (error: unknown) => {
    if (!isCurrentScope()) return '';
    const message = explain(error);
    // A denial can invalidate the Store while explaining it.
    if (!isCurrentScope()) updateError(message);
    return message;
  };
  const catalogueRefresh=useRef(0);
  const stockRead = useRef(0);
  async function loadStock(itemId: number) {
    if (!client || !session || !selected || busy || logoutPending || !isCurrentScope()) return;
    const storeId = selected.id;
    const request = ++stockRead.current;
    const isLatest = () => isCurrentScope() && request === stockRead.current;
    setBusy(true);
    setError("");
    setStockDetail({ storeId, itemId, result: "loading" });
    try {
      const result = await client.stockDetail(session, storeId, itemId);
      if (isLatest()) setStockDetail({ storeId, itemId, result });
    } catch (e) {
      if (!isLatest()) return;
      if (e instanceof ServiceError && [401, 403, 404].includes(e.status))
        setError(explainCurrent(e));
      setStockDetail({ storeId, itemId, result: "unavailable" });
    } finally {
      if (isLatest()) setBusy(false);
    }
  }
  const inventory = createMerchantInventoryActions({
    client, session, selected, busy, logoutPending, isWeb, nativeApi, nativeIdentity,
    stockDetail, setBusy, setError, setItems, setStockDetail, explain: explainCurrent, isCurrentScope,
  });
  async function updateCatalogItem(
    itemId: number,
    input: UpdateCatalogItemInput,
  ): Promise<OfferUpdateOutcome> {
    if (
      !client ||
      !session ||
      !selected ||
      busy ||
      logoutPending ||
      !isCurrentScope() ||
      !client.context(session)
    )
      return "unknown";
    setBusy(true);
    setError("");
    setNotice("");
    setStockDetail(null);
    try {
      await client.updateItem(session, selected.id, itemId, input);
      if (!isCurrentScope()) return "confirmed";
      setNotice("تم تحديث المنتج.");
      try {
        setItems(await client.items(session, selected.id));
      } catch (e) {
        if (!isCurrentScope()) return "confirmed";
        if (e instanceof ServiceError && [401, 403, 404].includes(e.status))
          explainCurrent(e);
        else setItems(null);
        updateError(
          "تم تأكيد الحفظ، لكن تعذر تحديث الكتالوج. حدّث المتجر لقراءة النسخة الحالية.",
        );
      }
      return "confirmed";
    } catch (e) {
      if (!isCurrentScope()) return "unknown";
      if (e instanceof ServiceError && [401, 403, 404].includes(e.status)) {
        setError(explainCurrent(e));
        return "unknown";
      }
      if (e instanceof ServiceError && e.status === 400) {
        setError("تحقق من بيانات المنتج.");
        return "rejected";
      }
      if (e instanceof ServiceError && e.status === 409) {
        setError("لم يُقبل التعديل. راجع النسخة الحالية وشروط المخزون.");
        try {
          setItems(await client.items(session, selected.id));
        } catch (readError) {
          if (
            readError instanceof ServiceError &&
            [401, 403, 404].includes(readError.status)
          )
            explainCurrent(readError);
        }
        return "conflict";
      }
      setError(
        "تعذر تأكيد نتيجة الحفظ. أعد تأكيد التعديل نفسه أو اقرأ الحالة الحالية.",
      );
      return "unknown";
    } finally {
      setBusy(false);
    }
  }
  async function refreshCatalogue(){
    if (!isCurrentScope()) return;
    if(!client||!session||!selected)throw new ServiceError(403);
    const request=++catalogueRefresh.current;
    let items: CatalogItem[];
    try {items=await client.items(session,selected.id);}
    catch (error) {
      if (isCurrentScope() && error instanceof ServiceError && [401,403,404].includes(error.status))
        explainCurrent(error);
      throw error;
    }
    if(request!==catalogueRefresh.current||!isCurrentScope())return;
    setItems(items);
    setNotice("تم تحديث الكتالوج.");
  }
  return {
    refreshCatalogue,
    loadStock,
    stockHistory: inventory.stockHistory,
    stockLocations: inventory.stockLocations,
    stockCounts: inventory.stockCounts,
    stockReceiving: inventory.stockReceiving,
    purchases: inventory.purchases,
    purchaseBatches: inventory.purchaseBatches,
    shipments: inventory.shipments,
    updateCatalogItem,
  };
}
