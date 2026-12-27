import type { MerchantInventoryOptions } from "./merchant-inventory-context";

/** Refresh both views after a confirmed stock command. A failed read cannot
 * invalidate the confirmed write, and stale balances must not remain actionable. */
export async function readBackMerchantStock(
  options: MerchantInventoryOptions,
  storeId: number,
  itemId: number,
): Promise<void> {
  const { client, session, isCurrentScope, setItems, setStockDetail, setError } = options;
  if (!client || !session || !isCurrentScope()) return;
  const [offers, snapshot] = await Promise.allSettled([
    Promise.resolve().then(() => client.items(session, storeId)),
    Promise.resolve().then(() => client.stockDetail(session, storeId, itemId)),
  ]);
  if (!isCurrentScope()) return;

  if (offers.status === "fulfilled") setItems(offers.value);
  else setItems(null);

  setStockDetail(previous =>
    previous?.storeId === storeId && previous.itemId === itemId
      ? { storeId, itemId, result: snapshot.status === "fulfilled" ? snapshot.value : "unavailable" }
      : previous,
  );
  if (offers.status === "rejected" || snapshot.status === "rejected")
    setError("تم تأكيد العملية، وتعذّر تحديث المنتجات أو رصيد المخزون. حدّث البيانات قبل إجراء تغيير جديد.");
}
