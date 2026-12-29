import {
  ServiceError,
  type StockLotAdjustmentInput,
  type UnsafeLotStopInput,
} from "@bthwani/api-client";
import { CommandStorageError, nativeCommandEnvironment } from "../../../commands/command-slot";
import { nativeCommandStorage, webCommandStorage } from "../../../commands/command-storage";
import type {
  LotCountCommand,
  PurchaseActions,
  PurchaseBatchActions,
} from "../contracts";
import type { MerchantInventoryOptions } from "../merchant-inventory-context";
import { readBackMerchantStock } from "../merchant-stock-readback";
import { purchaseBatchSlot, purchaseOrderSlot } from "./purchase-command-slots";
import { lotCountSlot, stockLotSlot, unsafeLotSlot } from "../commands/stock-command-slots";

export function createMerchantPurchaseActions(options: MerchantInventoryOptions) {
  const {
    client,
    session,
    selected,
    busy,
    logoutPending,
    isWeb,
    nativeApi,
    nativeIdentity,
    stockDetail,
    setBusy,
    setError,
  } = options;
  function batchSlot() {
    const scope = client && session ? client.context(session) : undefined;
    if (!scope || !selected) return null;
    if (isWeb) return purchaseBatchSlot(scope, selected.id, webCommandStorage);
    if (!nativeApi || !nativeIdentity) return null;
    return purchaseBatchSlot(
      scope,
      selected.id,
      nativeCommandStorage,
      nativeCommandEnvironment(nativeApi, nativeIdentity),
    );
  }
  const purchaseBatches: PurchaseBatchActions = {
    suppliers: async (after) => {
      if (!client || !session || !selected || logoutPending)
        throw new ServiceError(403);
      return client.suppliers(session, selected.id, after);
    },
    read: async (before) => {
      if (!client || !session || !selected || logoutPending)
        throw new ServiceError(403);
      return client.purchaseBatches(session, selected.id, before);
    },
    recovery: () => batchSlot()?.read() ?? (batchSlot() ? null : "unavailable"),
    submit: async (input) => {
      if (!client || !session || !selected || busy || logoutPending)
        throw new ServiceError(403);
      const slot = batchSlot();
      if (!slot) throw new CommandStorageError();
      const previous = slot.read();
      if (previous === "unavailable") throw new CommandStorageError();
      if (previous && JSON.stringify(previous) !== JSON.stringify(input))
        throw new ServiceError(403);
      if (!previous && !slot.write(input)) throw new CommandStorageError();
      setBusy(true);
      try {
        await client.createPurchaseBatch(session, selected.id, input);
        slot.remove(input.requestId);
      } catch (error) {
        if (error instanceof ServiceError && [400, 409].includes(error.status))
          slot.remove(input.requestId);
        throw error;
      } finally {
        setBusy(false);
      }
    },
  };
  function purchaseSlot(stockId: string) {
    const scope = client && session ? client.context(session) : undefined;
    if (!scope) return null;
    if (isWeb) return purchaseOrderSlot(scope, stockId, webCommandStorage);
    if (!nativeApi || !nativeIdentity) return null;
    return purchaseOrderSlot(
      scope,
      stockId,
      nativeCommandStorage,
      nativeCommandEnvironment(nativeApi, nativeIdentity),
    );
  }
  function lotSlot(root: string) {
    const scope = client && session ? client.context(session) : undefined;
    if (!scope) return null;
    if (isWeb) return stockLotSlot(scope, root, webCommandStorage);
    if (!nativeApi || !nativeIdentity) return null;
    return stockLotSlot(
      scope,
      root,
      nativeCommandStorage,
      nativeCommandEnvironment(nativeApi, nativeIdentity),
    );
  }
  function stopSlot(root:string) {
    const scope=client&&session?client.context(session):undefined;
    if(!scope)return null;
    if(isWeb)return unsafeLotSlot(scope,root,webCommandStorage);
    if(!nativeApi||!nativeIdentity)return null;
    return unsafeLotSlot(scope,root,nativeCommandStorage,nativeCommandEnvironment(nativeApi,nativeIdentity));
  }
  function countLotSlot(root: string) {
    const scope = client && session ? client.context(session) : undefined;
    if (!scope) return null;
    if (isWeb) return lotCountSlot(scope, root, webCommandStorage);
    if (!nativeApi || !nativeIdentity) return null;
    return lotCountSlot(
      scope,
      root,
      nativeCommandStorage,
      nativeCommandEnvironment(nativeApi, nativeIdentity),
    );
  }
  const purchases: PurchaseActions = {
    lotCounts: {
      read: async (item, stock, after) => {
        if (!client || !session || !selected || logoutPending)
          throw new ServiceError(403);
        return client.stockLotCountPage(
          session,
          selected.id,
          item,
          stock,
          after,
        );
      },
      recovery: (item, root) => {
        const slot = countLotSlot(root);
        if (!slot) return "unavailable";
        const pending = slot.read();
        if (!pending || pending === "unavailable") return pending;
        return pending.storeId === selected?.id && pending.itemId === item
          ? pending
          : "unavailable";
      },
      submit: async (root, command: LotCountCommand) => {
        if (
          !client ||
          !session ||
          !selected ||
          busy ||
          logoutPending ||
          command.storeId !== selected.id ||
          stockDetail?.storeId !== selected.id ||
          stockDetail.itemId !== command.itemId ||
          typeof stockDetail.result !== "object" ||
          stockDetail.result.stockId !== root
        )
          throw new ServiceError(403);
        const slot = countLotSlot(root);
        if (!slot) throw new ServiceError(403);
        const previous = slot.read();
        if (previous === "unavailable") throw new CommandStorageError();
        if (previous && JSON.stringify(previous) !== JSON.stringify(command))
          throw new ServiceError(403);
        if (!previous && !slot.write(command)) throw new CommandStorageError();
        setBusy(true);
        setError("");
        try {
          const receipt = await client.countStockLot(
            session,
            command.storeId,
            command.itemId,
            command.stockId,
            command.input,
          );
          slot.remove(command.input.requestId);
          await readBackMerchantStock(options, command.storeId, command.itemId);
          return receipt;
        } catch (error) {
          if (
            error instanceof ServiceError &&
            [400, 409].includes(error.status)
          )
            slot.remove(command.input.requestId);
          throw error;
        } finally {
          setBusy(false);
        }
      },
    },
    unsafeRecovery: (itemId,root) => {
      const slot=stopSlot(root);
      if(!slot)return "unavailable";
      const pending=slot.read();
      if(!pending||pending==="unavailable")return pending;
      return pending.storeId===selected?.id&&pending.itemId===itemId?pending.input:"unavailable";
    },
    stopUnsafe: async (itemId,root,input:UnsafeLotStopInput) => {
      if(!client||!session||!selected||busy||logoutPending||stockDetail?.storeId!==selected.id||
        stockDetail.itemId!==itemId||typeof stockDetail.result!=="object"||stockDetail.result.stockId!==root)
        throw new ServiceError(403);
      const storeId=selected.id,slot=stopSlot(root);
      if(!slot)throw new CommandStorageError();
      const previous=slot.read();
      if(previous==="unavailable")throw new CommandStorageError();
      if(previous&&(previous.storeId!==storeId||previous.itemId!==itemId||
        JSON.stringify(previous.input)!==JSON.stringify(input)))throw new ServiceError(403);
      if(!previous&&!slot.write({storeId,itemId,input}))throw new CommandStorageError();
      setBusy(true);
      try{
        await client.stopUnsafeLot(session,storeId,itemId,input);
        slot.remove(input.requestId);
        await readBackMerchantStock(options,storeId,itemId);
      }catch(error){
        if(error instanceof ServiceError&&[400,409].includes(error.status))slot.remove(input.requestId);
        throw error;
      }finally{setBusy(false)}
    },
    lotBalances: async (itemId, before) => {
      if (!client || !session || !selected || logoutPending)
        throw new ServiceError(403);
      return client.stockLotBalances(session, selected.id, itemId, before);
    },
    lotRecovery: (itemId, root) => {
      const slot = lotSlot(root);
      if (!slot) return "unavailable";
      const pending = slot.read();
      if (!pending || pending === "unavailable") return pending;
      return pending.storeId === selected?.id && pending.itemId === itemId
        ? pending.input
        : "unavailable";
    },
    adjustLot: async (itemId, root, input: StockLotAdjustmentInput) => {
      if (
        !client ||
        !session ||
        !selected ||
        busy ||
        logoutPending ||
        stockDetail?.storeId !== selected.id ||
        stockDetail.itemId !== itemId ||
        typeof stockDetail.result !== "object" ||
        stockDetail.result.stockId !== root
      )
        throw new ServiceError(403);
      const storeId = selected.id,
        slot = lotSlot(root);
      if (!slot) throw new ServiceError(403);
      const previous = slot.read();
      if (previous === "unavailable") throw new CommandStorageError();
      if (
        previous &&
        (previous.storeId !== storeId ||
          previous.itemId !== itemId ||
          JSON.stringify(previous.input) !== JSON.stringify(input))
      )
        throw new ServiceError(403);
      if (!previous && !slot.write({ storeId, itemId, input }))
        throw new CommandStorageError();
      setBusy(true);
      setError("");
      try {
        await client.adjustStockLot(session, storeId, itemId, input);
        slot.remove(input.requestId);
        await readBackMerchantStock(options, storeId, itemId);
      } catch (error) {
        if (error instanceof ServiceError && [400, 409].includes(error.status))
          slot.remove(input.requestId);
        throw error;
      } finally {
        setBusy(false);
      }
    },
    receipts: async (itemId, orderId, before) => {
      if (!client || !session || !selected || logoutPending)
        throw new ServiceError(403);
      return client.purchaseReceiptHistory(
        session,
        selected.id,
        itemId,
        orderId,
        before,
      );
    },
    rejections: async (itemId, orderId, before) => {
      if (!client || !session || !selected || logoutPending)
        throw new ServiceError(403);
      return client.purchaseDeliveryRejections(
        session,
        selected.id,
        itemId,
        orderId,
        before,
      );
    },
    lots: async (itemId, before) => {
      if (!client || !session || !selected || logoutPending)
        throw new ServiceError(403);
      return client.purchaseLots(session, selected.id, itemId, before);
    },
    searchLots: async (code, before) => {
      if (!client || !session || !selected || logoutPending)
        throw new ServiceError(403);
      return client.searchPurchaseLots(session, selected.id, code, before);
    },
    suppliers: async (after) => {
      if (!client || !session || !selected || logoutPending)
        throw new ServiceError(403);
      return client.suppliers(session, selected.id, after);
    },
    evidence: async (itemId) => {
      if (!client || !session || !selected || logoutPending)
        throw new ServiceError(403);
      return client.replenishmentEvidence(session, selected.id, itemId);
    },
    read: async (itemId, before) => {
      if (!client || !session || !selected || logoutPending)
        throw new ServiceError(403);
      return client.purchaseOrders(session, selected.id, itemId, before);
    },
    recovery: (itemId, stockId) => {
      const slot = purchaseSlot(stockId);
      if (!slot) return "unavailable";
      const saved = slot.read();
      if (
        saved &&
        saved !== "unavailable" &&
        (saved.storeId !== selected?.id || saved.itemId !== itemId)
      )
        return "unavailable";
      return saved;
    },
    submit: async (command) => {
      if (
        !client ||
        !session ||
        !selected ||
        busy ||
        logoutPending ||
        command.storeId !== selected.id ||
        stockDetail?.storeId !== selected.id ||
        stockDetail.itemId !== command.itemId ||
        typeof stockDetail.result !== "object" ||
        stockDetail.result.stockId !== command.stockId
      )
        throw new ServiceError(403);
      const slot = purchaseSlot(command.stockId);
      if (!slot) throw new ServiceError(403);
      const previous = slot.read();
      if (previous === "unavailable") throw new CommandStorageError();
      if (previous && JSON.stringify(previous) !== JSON.stringify(command))
        throw new ServiceError(403);
      if (!previous && !slot.write(command)) throw new CommandStorageError();
      setBusy(true);
      try {
        if (command.kind === "create")
          await client.createPurchaseOrder(
            session,
            command.storeId,
            command.itemId,
            command.input,
          );
        else if (command.kind === "supplier")
          await client.createSupplier(session, command.storeId, command.input);
        else if (command.kind === "supplier-status")
          await client.setSupplierActive(
            session,
            command.storeId,
            command.input.supplierId,
            command.input.revision,
            command.input.active,
          );
        else if (command.kind === "reject")
          await client.rejectPurchaseDelivery(
            session,
            command.storeId,
            command.itemId,
            command.orderId,
            command.input,
          );
        else if (command.kind === "cancel")
          await client.cancelPurchaseOrder(
            session,
            command.storeId,
            command.itemId,
            command.orderId,
            command.input,
          );
        else {
          if (command.lot)
            await client.receivePurchaseLot(
              session,
              command.storeId,
              command.itemId,
              command.orderId,
              { ...command.input, ...command.lot },
            );
          else
            await client.receivePurchaseOrder(
              session,
              command.storeId,
              command.itemId,
              command.orderId,
              command.input,
            );
          await readBackMerchantStock(options, command.storeId, command.itemId);
        }
        slot.remove(command.input.requestId);
      } catch (error) {
        if (error instanceof ServiceError && [400, 409].includes(error.status))
          slot.remove(command.input.requestId);
        throw error;
      } finally {
        setBusy(false);
      }
    },
  };
  return { purchaseBatches, purchases };
}
