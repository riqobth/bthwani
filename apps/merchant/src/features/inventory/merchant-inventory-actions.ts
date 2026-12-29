import {
  ServiceError,
  type StockCountInput,
  type StockReceiptInput,
} from "@bthwani/api-client";
import { CommandStorageError, nativeCommandEnvironment } from "../../commands/command-slot";
import { nativeCommandStorage, webCommandStorage } from "../../commands/command-storage";
import type {
  ReadStockHistory,
  StockLocationActions,
  StockCountActions,
  StockReceivingActions,
  ShipmentActions,
} from "./contracts";
import type { MerchantInventoryOptions } from "./merchant-inventory-context";
import { readBackMerchantStock } from "./merchant-stock-readback";
import { createMerchantPurchaseActions } from "./purchases/merchant-purchase-actions";

import {
  discrepancySlot,
  shipmentSlot,
  stockCountSlot,
  stockReceiptSlot,
  stockTransferSlot,
} from "./commands/stock-command-slots";

export function createMerchantInventoryActions(
  options: MerchantInventoryOptions,
) {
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
    setStockDetail,
    explain,
    isCurrentScope,
  } = options;
  const { purchaseBatches, purchases } = createMerchantPurchaseActions(options);
  async function readOlderStock<Page>(
    itemId: number,
    read: (
      api: NonNullable<typeof client>,
      s: NonNullable<typeof session>,
      storeId: number,
    ) => Promise<Page>,
  ): Promise<Page | null> {
    if (
      !client ||
      !session ||
      !selected ||
      busy ||
      logoutPending ||
      stockDetail?.storeId !== selected.id ||
      stockDetail.itemId !== itemId
    )
      return null;
    setBusy(true);
    setError("");
    try {
      const page = await read(client, session, selected.id);
      return isCurrentScope() ? page : null;
    } catch (e) {
      if (e instanceof ServiceError && [401, 403, 404].includes(e.status)) {
        setError(explain(e));
        setStockDetail({ storeId: selected.id, itemId, result: "unavailable" });
      }
      return null;
    } finally {
      setBusy(false);
    }
  }
  const stockHistory: ReadStockHistory = {
    movements: (itemId, stockId, before) =>
      readOlderStock(itemId, (api, s, storeId) =>
        api.stockMovements(s, storeId, itemId, stockId, before),
      ),
    reservations: (itemId, stockId, before) =>
      readOlderStock(itemId, (api, s, storeId) =>
        api.stockReservations(s, storeId, itemId, stockId, before),
      ),
  };
  function attemptSlot(stockId: string) {
    const scope = client && session ? client.context(session) : undefined;
    if (!scope) return null;
    if (isWeb) return stockTransferSlot(scope, stockId, webCommandStorage);
    if (!nativeApi || !nativeIdentity) return null;
    return stockTransferSlot(
      scope,
      stockId,
      nativeCommandStorage,
      nativeCommandEnvironment(nativeApi, nativeIdentity),
    );
  }
  function countSlot(stockId: string) {
    const scope = client && session ? client.context(session) : undefined;
    if (!scope) return null;
    if (isWeb) return stockCountSlot(scope, stockId, webCommandStorage);
    if (!nativeApi || !nativeIdentity) return null;
    return stockCountSlot(
      scope,
      stockId,
      nativeCommandStorage,
      nativeCommandEnvironment(nativeApi, nativeIdentity),
    );
  }
  function receiptSlot(stockId: string, branchId?: string) {
    const scope = client && session ? client.context(session) : undefined;
    if (!scope) return null;
    if (isWeb)
      return stockReceiptSlot(
        scope,
        stockId,
        webCommandStorage,
        undefined,
        branchId,
      );
    if (!nativeApi || !nativeIdentity) return null;
    return stockReceiptSlot(
      scope,
      stockId,
      nativeCommandStorage,
      nativeCommandEnvironment(nativeApi, nativeIdentity),
      branchId,
    );
  }
  function stockShipmentSlot(stockId: string) {
    const scope = client && session ? client.context(session) : undefined;
    if (!scope) return null;
    if (isWeb) return shipmentSlot(scope, stockId, webCommandStorage);
    if (!nativeApi || !nativeIdentity) return null;
    return shipmentSlot(
      scope,
      stockId,
      nativeCommandStorage,
      nativeCommandEnvironment(nativeApi, nativeIdentity),
    );
  }
  function discrepancyCommandSlot(stockId: string) {
    const scope = client && session ? client.context(session) : undefined;
    if (!scope) return null;
    if (isWeb) return discrepancySlot(scope, stockId, webCommandStorage);
    if (!nativeApi || !nativeIdentity) return null;
    return discrepancySlot(scope, stockId, nativeCommandStorage, nativeCommandEnvironment(nativeApi, nativeIdentity));
  }
  const shipments: ShipmentActions = {
    lots: async (itemId, shipmentId, after) => {
      if (!client || !session || !selected || logoutPending)
        throw new ServiceError(403);
      return client.stockShipmentLots(
        session,
        selected.id,
        itemId,
        shipmentId,
        after,
      );
    },
    expiry: async (itemId, shipmentId, after) => {
      if (!client || !session || !selected || logoutPending)
        throw new ServiceError(403);
      return client.stockShipmentExpiryReview(
        session,
        selected.id,
        itemId,
        shipmentId,
        after,
      );
    },
    events: async (itemId, shipmentId, before) => {
      if (!client || !session || !selected || logoutPending)
        throw new ServiceError(403);
      return client.stockShipmentEvents(
        session,
        selected.id,
        itemId,
        shipmentId,
        before,
      );
    },
    read: async (itemId, before) => {
      if (!client || !session || !selected || logoutPending)
        throw new ServiceError(403);
      return client.stockShipments(session, selected.id, itemId, before);
    },
    discrepancies: async (itemId, shipmentId, before) => {
      if (!client || !session || !selected || logoutPending)
        throw new ServiceError(403);
      return client.listStockShipmentDiscrepancies(
        session,
        selected.id,
        itemId,
        shipmentId,
        before,
      );
    },
    discrepancyRecovery: (itemId, stockId) => {
      const slot = discrepancyCommandSlot(stockId);
      if (!slot) return "unavailable";
      const pending = slot.read();
      if (!pending || pending === "unavailable") return pending;
      return pending.storeId === selected?.id && pending.itemId === itemId ? pending : "unavailable";
    },
    submitDiscrepancy: async command => {
      if (!client || !session || !selected || busy || logoutPending ||
        command.storeId !== selected.id || stockDetail?.storeId !== selected.id ||
        stockDetail.itemId !== command.itemId || typeof stockDetail.result !== "object" ||
        stockDetail.result.stockId !== command.stockId) throw new ServiceError(403);
      const slot = discrepancyCommandSlot(command.stockId);
      if (!slot) throw new CommandStorageError();
      const previous = slot.read();
      if (previous === "unavailable") throw new CommandStorageError();
      if (previous && JSON.stringify(previous) !== JSON.stringify(command)) throw new ServiceError(403);
      if (!previous && !slot.write(command)) throw new CommandStorageError();
      setBusy(true);
      try {
        const result = command.kind === "report"
          ? await client.reportStockShipmentDiscrepancy(session, selected.id, command.itemId, command.shipmentId, command.input)
          : await client.reviewStockShipmentDiscrepancy(session, selected.id, command.itemId, command.shipmentId, command.discrepancyId, command.input);
        if (command.kind === "review" && command.input.decision === "approve")
          await readBackMerchantStock(options, selected.id, command.itemId);
        slot.remove(command.input.requestId);
        return result;
      } catch (error) {
        if (error instanceof ServiceError && [400, 409].includes(error.status)) slot.remove(command.input.requestId);
        throw error;
      } finally { setBusy(false); }
    },
    recovery: (itemId, stockId) => {
      const slot = stockShipmentSlot(stockId);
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
      const slot = stockShipmentSlot(command.stockId);
      if (!slot) throw new ServiceError(403);
      const previous = slot.read();
      if (previous === "unavailable") throw new CommandStorageError();
      if (previous && JSON.stringify(previous) !== JSON.stringify(command))
        throw new ServiceError(403);
      if (!previous && !slot.write(command)) throw new CommandStorageError();
      setBusy(true);
      try {
        await client.recordStockShipment(
          session,
          command.storeId,
          command.itemId,
          command.input,
        );
        await readBackMerchantStock(options, command.storeId, command.itemId);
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
  const stockReceiving: StockReceivingActions = {
    recovery: (itemId, stockId, branchId) => {
      const slot = receiptSlot(stockId, branchId);
      if (!slot) return "unverified";
      const pending = slot.read();
      if (pending === "unavailable") return "unavailable";
      if (!pending) return null;
      return pending.storeId === selected?.id && pending.itemId === itemId
        ? pending.input
        : "different-offer";
    },
    receive: async (itemId, stockId, input: StockReceiptInput) => {
      if (
        !client ||
        !session ||
        !selected ||
        busy ||
        logoutPending ||
        input.stockId !== stockId ||
        stockDetail?.storeId !== selected.id ||
        stockDetail.itemId !== itemId ||
        typeof stockDetail.result !== "object" ||
        stockDetail.result.stockId !== stockId
      )
        throw new ServiceError(403);
      const storeId = selected.id,
        slot = receiptSlot(stockId, input.branchId);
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
        const receipt = await client.receiveStock(
          session,
          storeId,
          itemId,
          input,
        );
        slot.remove(input.requestId);
        await readBackMerchantStock(options, storeId, itemId);
        return receipt;
      } catch (error) {
        if (error instanceof ServiceError && [400, 409].includes(error.status))
          slot.remove(input.requestId);
        throw error;
      } finally {
        setBusy(false);
      }
    },
  };
  const stockCounts: StockCountActions = {
    history: (itemId, stockId, before) =>
      readOlderStock(itemId, (api, s, storeId) =>
        api.countApprovalHistory(s, storeId, itemId, stockId, before),
      ),
    recovery: (itemId, stockId) => {
      const slot = countSlot(stockId);
      if (!slot) return "unverified";
      const pending = slot.read();
      if (pending === "unavailable") return "unavailable";
      if (!pending) return null;
      return pending.storeId === selected?.id && pending.itemId === itemId
        ? pending.input
        : "different-offer";
    },
    count: async (itemId, stockId, input: StockCountInput) => {
      if (
        !client ||
        !session ||
        !selected ||
        busy ||
        logoutPending ||
        input.stockId !== stockId ||
        stockDetail?.storeId !== selected.id ||
        stockDetail.itemId !== itemId ||
        typeof stockDetail.result !== "object" ||
        (!input.branchId && stockDetail.result.stockId !== stockId)
      )
        throw new ServiceError(403);
      const storeId = selected.id,
        slot = countSlot(stockId);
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
        const receipt = await client.countStock(
          session,
          storeId,
          itemId,
          input,
        );
        slot.remove(input.requestId);
        await readBackMerchantStock(options, storeId, itemId);
        return receipt;
      } catch (error) {
        if (error instanceof ServiceError && [400, 409].includes(error.status))
          slot.remove(input.requestId);
        throw error;
      } finally {
        setBusy(false);
      }
    },
  };
  const stockLocations: StockLocationActions = {
    recovery: (itemId, stockId) => {
      const slot = attemptSlot(stockId);
      if (!slot) return "unverified";
      const pending = slot.read();
      if (pending === "unavailable") return "unavailable";
      if (!pending) return null;
      return pending.storeId === selected?.id && pending.itemId === itemId
        ? pending.input
        : "different-offer";
    },
    read: async (itemId) => {
      if (
        !client ||
        !session ||
        !selected ||
        logoutPending ||
        stockDetail?.storeId !== selected.id ||
        stockDetail.itemId !== itemId
      )
        throw new ServiceError(403);
      return client.stockLocations(session, selected.id, itemId);
    },
    transfer: async (itemId, stockId, input) => {
      if (
        !client ||
        !session ||
        !selected ||
        busy ||
        logoutPending ||
        stockDetail?.storeId !== selected.id ||
        stockDetail.itemId !== itemId
      )
        throw new ServiceError(403);
      const storeId = selected.id;
      if (
        typeof stockDetail.result !== "object" ||
        stockDetail.result.stockId !== stockId
      )
        throw new ServiceError(403);
      const slot = attemptSlot(stockId);
      if (!slot) throw new ServiceError(403);
      const previous = slot.read();
      if (previous === "unavailable") throw new CommandStorageError();
      if (
        previous &&
        (previous.storeId !== storeId ||
          previous.itemId !== itemId ||
          previous.input.requestId !== input.requestId ||
          previous.input.branchId !== input.branchId ||
          previous.input.direction !== input.direction ||
          previous.input.quantity !== input.quantity ||
          previous.input.revision !== input.revision)
      )
        throw new ServiceError(403);
      if (!previous && !slot.write({ storeId, itemId, input }))
        throw new CommandStorageError();
      const finish = () => slot.remove(input.requestId);
      setBusy(true);
      setError("");
      try {
        const result = await client.transferStock(
          session,
          storeId,
          itemId,
          stockId,
          input,
        );
        finish();
        await readBackMerchantStock(options, storeId, itemId);
        return result;
      } catch (e) {
        if (e instanceof ServiceError && [400, 409].includes(e.status))
          finish();
        throw e;
      } finally {
        setBusy(false);
      }
    },
  };
  return {
    stockHistory,
    shipments,
    purchaseBatches,
    purchases,
    stockReceiving,
    stockCounts,
    stockLocations,
  };
}
