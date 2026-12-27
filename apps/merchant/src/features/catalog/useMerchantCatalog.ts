import {lotCountSlot,type LotCountCommand} from '../inventory/lot-count-slot';
import {
ServiceError,
type CatalogItem,
type CreateSharedOfferInput,
type productClient,
type Session,
type Store,
type StockCountInput,
type StockReceiptInput,
type StockLotAdjustmentInput,
type UpdateCatalogItemInput,
} from "@bthwani/api-client";
import {useRef,type Dispatch,type SetStateAction} from "react";
import {
nativeStockTransferEnvironment,
stockTransferSlot,
StockTransferStorageError,
} from "../inventory/stock-transfer-slot";
import {
nativeStockTransferStorage,
webStockTransferStorage,
} from "../inventory/stock-transfer-storage";
import type { ReadStockHistory,StockInspection } from "../inventory/StockDetailPanel";
import type { StockLocationActions } from "../inventory/StockTransferPanel";
import type { StockCountActions } from "../inventory/StockCountPanel";
import {stockCountSlot} from "../inventory/stock-count-slot";
import {stockLotSlot} from '../inventory/stock-lot-slot';
import {shipmentSlot} from '../inventory/shipment-slot';
import type {ShipmentActions} from '../inventory/StockShipmentsPanel';
import {purchaseBatchSlot} from '../inventory/purchase-batch-slot';
import type {PurchaseBatchActions} from '../inventory/PurchaseBatchesPanel';
import {purchaseOrderSlot} from '../inventory/purchase-order-slot';
import type {PurchaseActions} from '../inventory/PurchaseOrdersPanel';
import {stockReceiptSlot} from "../inventory/stock-receipt-slot";
import type {StockReceivingActions} from "../inventory/StockReceivingPanel";
import type { CatalogAttempt } from "./catalog-attempt";
import type { OfferUpdateOutcome } from "./OfferEditForm";

type Client = ReturnType<typeof productClient>;
type Options = {
  client: Client | null;
  session: Session | null;
  selected: Store | null;
  busy: boolean;
  logoutPending: boolean;
  isWeb: boolean;
  nativeApi: string | undefined;
  nativeIdentity: string | undefined;
  setBusy: (value: boolean) => void;
  setError: (value: string) => void;
  setNotice: (value: string) => void;
  setItems: (items: CatalogItem[] | null) => void;
  stockDetail: StockInspection | null;
  setStockDetail: Dispatch<SetStateAction<StockInspection | null>>;
  beginCatalogue: (attempt: CatalogAttempt) => boolean;
  rememberCatalogue: (attempt: CatalogAttempt | null) => void;
  explain: (error: unknown) => string;
  clearData: () => void;
};
export function useMerchantCatalog({
  client,
  session,
  selected,
  busy,
  logoutPending,
  isWeb,
  nativeApi,
  nativeIdentity,
  setBusy: updateBusy,
  setError: updateError,
  setNotice: updateNotice,
  setItems: updateItems,
  stockDetail,
  setStockDetail: updateStockDetail,
  beginCatalogue: startCatalogue,
  rememberCatalogue: updateCatalogue,
  explain,
  clearData: resetData,
}: Options) {
  const catalogueScope = useRef({ client, session, storeId: selected?.id, logoutPending, generation: 0 });
  const previousScope = catalogueScope.current;
  if (previousScope.client !== client || previousScope.session !== session ||
      previousScope.storeId !== selected?.id || previousScope.logoutPending !== logoutPending) {
    catalogueScope.current = {
      client, session, storeId: selected?.id, logoutPending, generation: previousScope.generation + 1,
    };
  }
  const generation = catalogueScope.current.generation;
  const isCurrentScope = () => catalogueScope.current.generation === generation;
  // A response belongs to the store and session that started it, even if the
  // user has since selected another store or returned to the original one.
  const setBusy = (value: boolean) => { if (isCurrentScope()) updateBusy(value); };
  const setError = (value: string) => { if (isCurrentScope()) updateError(value); };
  const setNotice = (value: string) => { if (isCurrentScope()) updateNotice(value); };
  const setItems = (value: CatalogItem[] | null) => { if (isCurrentScope()) updateItems(value); };
  const setStockDetail: typeof updateStockDetail = value => { if (isCurrentScope()) updateStockDetail(value); };
  const beginCatalogue = (value: CatalogAttempt) => isCurrentScope() && startCatalogue(value);
  const rememberCatalogue = (value: CatalogAttempt | null) => { if (isCurrentScope()) updateCatalogue(value); };
  const clearData = () => { if (isCurrentScope()) resetData(); };
  const catalogueRefresh=useRef(0);
  const stockRead = useRef(0);
  async function loadStock(itemId: number) {
    if (!client || !session || !selected || busy || logoutPending) return;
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
        setError(explain(e));
      setStockDetail({ storeId, itemId, result: "unavailable" });
    } finally {
      if (isLatest()) setBusy(false);
    }
  }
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
    if (isWeb)
      return stockTransferSlot(scope, stockId, webStockTransferStorage);
    if (!nativeApi || !nativeIdentity) return null;
    return stockTransferSlot(
      scope,
      stockId,
      nativeStockTransferStorage,
      nativeStockTransferEnvironment(nativeApi, nativeIdentity),
    );
  }
  function countSlot(stockId:string){
    const scope=client&&session?client.context(session):undefined;
    if(!scope)return null;
    if(isWeb)return stockCountSlot(scope,stockId,webStockTransferStorage);
    if(!nativeApi||!nativeIdentity)return null;
    return stockCountSlot(scope,stockId,nativeStockTransferStorage,nativeStockTransferEnvironment(nativeApi,nativeIdentity));
  }
  function receiptSlot(stockId:string,branchId?:string){
    const scope=client&&session?client.context(session):undefined;
    if(!scope)return null;
    if(isWeb)return stockReceiptSlot(scope,stockId,webStockTransferStorage,undefined,branchId);
    if(!nativeApi||!nativeIdentity)return null;
    return stockReceiptSlot(scope,stockId,nativeStockTransferStorage,nativeStockTransferEnvironment(nativeApi,nativeIdentity),branchId);
  }
  function stockShipmentSlot(stockId:string){
    const scope=client&&session?client.context(session):undefined;
    if(!scope)return null;
    if(isWeb)return shipmentSlot(scope,stockId,webStockTransferStorage);
    if(!nativeApi||!nativeIdentity)return null;
    return shipmentSlot(scope,stockId,nativeStockTransferStorage,nativeStockTransferEnvironment(nativeApi,nativeIdentity));
  }
  const shipments:ShipmentActions={
    lots:async(itemId,shipmentId,after)=>{
      if(!client||!session||!selected||logoutPending)throw new ServiceError(403);
      return client.stockShipmentLots(session,selected.id,itemId,shipmentId,after);
    },
    expiry:async(itemId,shipmentId,after)=>{
      if(!client||!session||!selected||logoutPending)throw new ServiceError(403);
      return client.stockShipmentExpiryReview(session,selected.id,itemId,shipmentId,after);
    },
    events:async(itemId,shipmentId,before)=>{
      if(!client||!session||!selected||logoutPending)throw new ServiceError(403);
      return client.stockShipmentEvents(session,selected.id,itemId,shipmentId,before);
    },
    read:async(itemId,before)=>{
      if(!client||!session||!selected||logoutPending)throw new ServiceError(403);
      return client.stockShipments(session,selected.id,itemId,before);
    },
    recovery:(itemId,stockId)=>{
      const slot=stockShipmentSlot(stockId);
      if(!slot)return 'unavailable';
      const saved=slot.read();
      if(saved&&saved!=='unavailable'&&(saved.storeId!==selected?.id||saved.itemId!==itemId))return 'unavailable';
      return saved;
    },
    submit:async(command)=>{
      if(!client||!session||!selected||busy||logoutPending||command.storeId!==selected.id||
       stockDetail?.storeId!==selected.id||stockDetail.itemId!==command.itemId||
       typeof stockDetail.result!=='object'||stockDetail.result.stockId!==command.stockId)throw new ServiceError(403);
      const slot=stockShipmentSlot(command.stockId);
      if(!slot)throw new ServiceError(403);
      const previous=slot.read();
      if(previous==='unavailable')throw new StockTransferStorageError();
      if(previous&&JSON.stringify(previous)!==JSON.stringify(command))throw new ServiceError(403);
      if(!previous&&!slot.write(command))throw new StockTransferStorageError();
      setBusy(true);
      try{
       await client.recordStockShipment(session,command.storeId,command.itemId,command.input);
       const [offers,snapshot]=await Promise.allSettled([client.items(session,command.storeId),client.stockDetail(session,command.storeId,command.itemId)]);
       if(offers.status==='fulfilled')setItems(offers.value);
       else setError('سُجّلت حركة الشحنة؛ حدّث المنتجات قبل تعديل المخزون.');
       if(snapshot.status==='fulfilled')setStockDetail({storeId:command.storeId,itemId:command.itemId,result:snapshot.value});
       slot.remove(command.input.requestId);
      }catch(error){
       if(error instanceof ServiceError&&[400,409].includes(error.status))slot.remove(command.input.requestId);
       throw error;
      }finally{setBusy(false)}
    }
  };
  function batchSlot(){
    const scope=client&&session?client.context(session):undefined;
    if(!scope||!selected)return null;
    if(isWeb)return purchaseBatchSlot(scope,selected.id,webStockTransferStorage);
    if(!nativeApi||!nativeIdentity)return null;
    return purchaseBatchSlot(scope,selected.id,nativeStockTransferStorage,nativeStockTransferEnvironment(nativeApi,nativeIdentity));
  }
  const purchaseBatches:PurchaseBatchActions={
    suppliers:async after=>{
      if(!client||!session||!selected||logoutPending)throw new ServiceError(403);
      return client.suppliers(session,selected.id,after);
    },
    read:async before=>{
      if(!client||!session||!selected||logoutPending)throw new ServiceError(403);
      return client.purchaseBatches(session,selected.id,before);
    },
    recovery:()=>batchSlot()?.read()??(batchSlot()?null:'unavailable'),
    submit:async input=>{
      if(!client||!session||!selected||busy||logoutPending)throw new ServiceError(403);
      const slot=batchSlot();if(!slot)throw new StockTransferStorageError();
      const previous=slot.read();
      if(previous==='unavailable')throw new StockTransferStorageError();
      if(previous&&JSON.stringify(previous)!==JSON.stringify(input))throw new ServiceError(403);
      if(!previous&&!slot.write(input))throw new StockTransferStorageError();
      setBusy(true);
      try{await client.createPurchaseBatch(session,selected.id,input);slot.remove(input.requestId)}
      catch(error){if(error instanceof ServiceError&&[400,409].includes(error.status))slot.remove(input.requestId);throw error}
      finally{setBusy(false)}
    }
  };
  function purchaseSlot(stockId:string){
    const scope=client&&session?client.context(session):undefined;
    if(!scope)return null;
    if(isWeb)return purchaseOrderSlot(scope,stockId,webStockTransferStorage);
    if(!nativeApi||!nativeIdentity)return null;
    return purchaseOrderSlot(scope,stockId,nativeStockTransferStorage,nativeStockTransferEnvironment(nativeApi,nativeIdentity));
  }
  function lotSlot(root:string){
    const scope=client&&session?client.context(session):undefined;
    if(!scope)return null;
    if(isWeb)return stockLotSlot(scope,root,webStockTransferStorage);
    if(!nativeApi||!nativeIdentity)return null;
    return stockLotSlot(scope,root,nativeStockTransferStorage,nativeStockTransferEnvironment(nativeApi,nativeIdentity));
  }
  function countLotSlot(root:string){
    const scope=client&&session?client.context(session):undefined;
    if(!scope)return null;
    if(isWeb)return lotCountSlot(scope,root,webStockTransferStorage);
    if(!nativeApi||!nativeIdentity)return null;
    return lotCountSlot(scope,root,nativeStockTransferStorage,nativeStockTransferEnvironment(nativeApi,nativeIdentity));
  }
  const purchases:PurchaseActions={
    lotCounts:{
      read:async(item,stock,after)=>{
        if(!client||!session||!selected||logoutPending)throw new ServiceError(403);
        return client.stockLotCountPage(session,selected.id,item,stock,after);
      },
      recovery:(item,root)=>{
        const slot=countLotSlot(root);if(!slot)return 'unavailable';
        const pending=slot.read();
        if(!pending||pending==='unavailable')return pending;
        return pending.storeId===selected?.id&&pending.itemId===item?pending:'unavailable';
      },
      submit:async(root,command:LotCountCommand)=>{
        if(!client||!session||!selected||busy||logoutPending||command.storeId!==selected.id||
          stockDetail?.storeId!==selected.id||stockDetail.itemId!==command.itemId||
          typeof stockDetail.result!=='object'||stockDetail.result.stockId!==root)throw new ServiceError(403);
        const slot=countLotSlot(root);if(!slot)throw new ServiceError(403);
        const previous=slot.read();
        if(previous==='unavailable')throw new StockTransferStorageError();
        if(previous&&JSON.stringify(previous)!==JSON.stringify(command))throw new ServiceError(403);
        if(!previous&&!slot.write(command))throw new StockTransferStorageError();
        setBusy(true);setError('');
        try{
          const receipt=await client.countStockLot(session,command.storeId,command.itemId,command.stockId,command.input);
          slot.remove(command.input.requestId);
          const [offers,snapshot]=await Promise.allSettled([client.items(session,command.storeId),client.stockDetail(session,command.storeId,command.itemId)]);
          if(offers.status==='fulfilled')setItems(offers.value);else setError('سُجّل الجرد. حدّث المنتجات قبل تعديل المخزون.');
          if(snapshot.status==='fulfilled')setStockDetail({storeId:command.storeId,itemId:command.itemId,result:snapshot.value});
          return receipt;
        }catch(error){
          if(error instanceof ServiceError&&[400,409].includes(error.status))slot.remove(command.input.requestId);
          throw error;
        }finally{setBusy(false)}
      },
    },
    lotBalances:async(itemId,before)=>{
      if(!client||!session||!selected||logoutPending)throw new ServiceError(403);
      return client.stockLotBalances(session,selected.id,itemId,before);
    },
    lotRecovery:(itemId,root)=>{
      const slot=lotSlot(root);if(!slot)return 'unavailable';
      const pending=slot.read();
      if(!pending||pending==='unavailable')return pending;
      return pending.storeId===selected?.id&&pending.itemId===itemId?pending.input:'unavailable';
    },
    adjustLot:async(itemId,root,input:StockLotAdjustmentInput)=>{
      if(!client||!session||!selected||busy||logoutPending||stockDetail?.storeId!==selected.id||
        stockDetail.itemId!==itemId||typeof stockDetail.result!=='object'||stockDetail.result.stockId!==root)throw new ServiceError(403);
      const storeId=selected.id,slot=lotSlot(root);if(!slot)throw new ServiceError(403);
      const previous=slot.read();
      if(previous==='unavailable')throw new StockTransferStorageError();
      if(previous&&(previous.storeId!==storeId||previous.itemId!==itemId||JSON.stringify(previous.input)!==JSON.stringify(input)))throw new ServiceError(403);
      if(!previous&&!slot.write({storeId,itemId,input}))throw new StockTransferStorageError();
      setBusy(true);setError('');
      try{
        await client.adjustStockLot(session,storeId,itemId,input);slot.remove(input.requestId);
        const [offers,snapshot]=await Promise.allSettled([client.items(session,storeId),client.stockDetail(session,storeId,itemId)]);
        if(offers.status==='fulfilled')setItems(offers.value);else setError('سُجّل تعديل الدفعة. حدّث المنتجات قبل تعديل المخزون.');
        if(snapshot.status==='fulfilled')setStockDetail({storeId,itemId,result:snapshot.value});
      }catch(error){
        if(error instanceof ServiceError&&[400,409].includes(error.status))slot.remove(input.requestId);
        throw error;
      }finally{setBusy(false)}
    },
    receipts:async(itemId,orderId,before)=>{
      if(!client||!session||!selected||logoutPending)throw new ServiceError(403);
      return client.purchaseReceiptHistory(session,selected.id,itemId,orderId,before);
    },
    rejections:async(itemId,orderId,before)=>{
      if(!client||!session||!selected||logoutPending)throw new ServiceError(403);
      return client.purchaseDeliveryRejections(session,selected.id,itemId,orderId,before);
    },
    lots:async(itemId,before)=>{
      if(!client||!session||!selected||logoutPending)throw new ServiceError(403);
      return client.purchaseLots(session,selected.id,itemId,before);
    },
    searchLots:async(code,before)=>{
      if(!client||!session||!selected||logoutPending)throw new ServiceError(403);
      return client.searchPurchaseLots(session,selected.id,code,before);
    },
    suppliers:async(after)=>{
      if(!client||!session||!selected||logoutPending)throw new ServiceError(403);
      return client.suppliers(session,selected.id,after);
    },
    evidence:async(itemId)=>{
      if(!client||!session||!selected||logoutPending)throw new ServiceError(403);
      return client.replenishmentEvidence(session,selected.id,itemId);
    },
    read:async(itemId,before)=>{
      if(!client||!session||!selected||logoutPending)throw new ServiceError(403);
      return client.purchaseOrders(session,selected.id,itemId,before);
    },
    recovery:(itemId,stockId)=>{
      const slot=purchaseSlot(stockId);
      if(!slot)return 'unavailable';
      const saved=slot.read();
      if(saved&&saved!=='unavailable'&&(saved.storeId!==selected?.id||saved.itemId!==itemId))return 'unavailable';
      return saved;
    },
    submit:async(command)=>{
      if(!client||!session||!selected||busy||logoutPending||command.storeId!==selected.id||
       stockDetail?.storeId!==selected.id||stockDetail.itemId!==command.itemId||
       typeof stockDetail.result!=='object'||stockDetail.result.stockId!==command.stockId)throw new ServiceError(403);
      const slot=purchaseSlot(command.stockId);
      if(!slot)throw new ServiceError(403);
      const previous=slot.read();
      if(previous==='unavailable')throw new StockTransferStorageError();
      if(previous&&JSON.stringify(previous)!==JSON.stringify(command))throw new ServiceError(403);
      if(!previous&&!slot.write(command))throw new StockTransferStorageError();
      setBusy(true);
      try{
       if(command.kind==='create')await client.createPurchaseOrder(session,command.storeId,command.itemId,command.input);
       else if(command.kind==='supplier')await client.createSupplier(session,command.storeId,command.input);
       else if(command.kind==='supplier-status')await client.setSupplierActive(session,command.storeId,command.input.supplierId,command.input.revision,command.input.active);
       else if(command.kind==='reject')await client.rejectPurchaseDelivery(session,command.storeId,command.itemId,command.orderId,command.input);
       else if(command.kind==='cancel')await client.cancelPurchaseOrder(session,command.storeId,command.itemId,command.orderId,command.input);
       else{
        if(command.lot)await client.receivePurchaseLot(session,command.storeId,command.itemId,command.orderId,{...command.input,...command.lot});
        else await client.receivePurchaseOrder(session,command.storeId,command.itemId,command.orderId,command.input);
        const [offers,snapshot]=await Promise.allSettled([client.items(session,command.storeId),client.stockDetail(session,command.storeId,command.itemId)]);
        if(offers.status==='fulfilled')setItems(offers.value);
        else setError('سُجّل الاستلام؛ حدّث المنتجات قبل تعديل المخزون.');
        if(snapshot.status==='fulfilled')setStockDetail({storeId:command.storeId,itemId:command.itemId,result:snapshot.value});
       }
       slot.remove(command.input.requestId);
      }catch(error){
       if(error instanceof ServiceError&&[400,409].includes(error.status))slot.remove(command.input.requestId);
       throw error;
      }finally{setBusy(false)}
    }
  };
  const stockReceiving:StockReceivingActions={
    recovery:(itemId,stockId,branchId)=>{
      const slot=receiptSlot(stockId,branchId);
      if(!slot)return "unverified";
      const pending=slot.read();
      if(pending==="unavailable")return "unavailable";
      if(!pending)return null;
      return pending.storeId===selected?.id&&pending.itemId===itemId?pending.input:"different-offer";
    },
    receive:async(itemId,stockId,input:StockReceiptInput)=>{
      if(!client||!session||!selected||busy||logoutPending||input.stockId!==stockId||
        stockDetail?.storeId!==selected.id||stockDetail.itemId!==itemId||
        typeof stockDetail.result!=="object"||stockDetail.result.stockId!==stockId)throw new ServiceError(403);
      const storeId=selected.id,slot=receiptSlot(stockId,input.branchId);
      if(!slot)throw new ServiceError(403);
      const previous=slot.read();
      if(previous==="unavailable")throw new StockTransferStorageError();
      if(previous&&(previous.storeId!==storeId||previous.itemId!==itemId||
        JSON.stringify(previous.input)!==JSON.stringify(input)))throw new ServiceError(403);
      if(!previous&&!slot.write({storeId,itemId,input}))throw new StockTransferStorageError();
      setBusy(true);setError("");
      try{
        const receipt=await client.receiveStock(session,storeId,itemId,input);
        slot.remove(input.requestId);
        const [offers,snapshot]=await Promise.allSettled([client.items(session,storeId),client.stockDetail(session,storeId,itemId)]);
        if(offers.status==="fulfilled")setItems(offers.value);
        else setError("سُجّل الاستلام؛ حدّث المنتجات قبل تعديل المخزون.");
        if(snapshot.status==="fulfilled")setStockDetail({storeId,itemId,result:snapshot.value});
        return receipt;
      }catch(error){
        if(error instanceof ServiceError&&[400,409].includes(error.status))slot.remove(input.requestId);
        throw error;
      }finally{setBusy(false)}
    }
  };
  const stockCounts:StockCountActions={
    history:(itemId,stockId,before)=>readOlderStock(itemId,(api,s,storeId)=>api.countApprovalHistory(s,storeId,itemId,stockId,before)),
    recovery:(itemId,stockId)=>{
      const slot=countSlot(stockId);
      if(!slot)return "unverified";
      const pending=slot.read();
      if(pending==="unavailable")return "unavailable";
      if(!pending)return null;
      return pending.storeId===selected?.id&&pending.itemId===itemId?pending.input:"different-offer";
    },
    count:async(itemId,stockId,input:StockCountInput)=>{
      if(!client||!session||!selected||busy||logoutPending||input.stockId!==stockId||stockDetail?.storeId!==selected.id||
        stockDetail.itemId!==itemId||typeof stockDetail.result!=="object"||
        (!input.branchId&&stockDetail.result.stockId!==stockId))
        throw new ServiceError(403);
      const storeId=selected.id,slot=countSlot(stockId);
      if(!slot)throw new ServiceError(403);
      const previous=slot.read();
      if(previous==="unavailable")throw new StockTransferStorageError();
      if(previous&&(previous.storeId!==storeId||previous.itemId!==itemId||
        JSON.stringify(previous.input)!==JSON.stringify(input)))throw new ServiceError(403);
      if(!previous&&!slot.write({storeId,itemId,input}))throw new StockTransferStorageError();
      setBusy(true);setError("");
      try{
        const receipt=await client.countStock(session,storeId,itemId,input);
        slot.remove(input.requestId);
        const [offers,snapshot]=await Promise.allSettled([
          client.items(session,storeId),client.stockDetail(session,storeId,itemId)
        ]);
        if(offers.status==="fulfilled")setItems(offers.value);
        else setError("سُجّل الجرد؛ حدّث المنتجات قبل تعديل المخزون.");
        if(snapshot.status==="fulfilled")setStockDetail({storeId,itemId,result:snapshot.value});
        return receipt;
      }catch(error){
        if(error instanceof ServiceError&&[400,409].includes(error.status))slot.remove(input.requestId);
        throw error;
      }finally{setBusy(false)}
    }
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
      if (previous === "unavailable") throw new StockTransferStorageError();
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
        throw new StockTransferStorageError();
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
        const [offers, snapshot] = await Promise.allSettled([
          client.items(session, storeId),
          client.stockDetail(session, storeId, itemId),
        ]);
        if (offers.status === "fulfilled") setItems(offers.value);
        else setError("سُجّل النقل؛ حدّث المتجر قبل تعديل كميات الكتالوج.");
        if (snapshot.status === "fulfilled")
          setStockDetail({ storeId, itemId, result: snapshot.value });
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
  async function createSharedOffer(
    itemId: number,
    input: CreateSharedOfferInput,
  ): Promise<"confirmed" | "rejected" | "unknown"> {
    if (!client || !session || !selected || busy || logoutPending)
      return "unknown";
    const scope = client.context(session);
    if (!scope) {
      setError("لم يتم تأكيد سياق الحساب. حدّث المتاجر.");
      return "unknown";
    }
    if (
      !beginCatalogue({
        kind: "shared",
        scope,
        storeId: selected.id,
        sourceItemId: itemId,
        input,
      })
    )
      return "unknown";
    setBusy(true);
    setError("");
    setNotice("");
    setStockDetail(null);
    try {
      await client.createSharedOffer(session, selected.id, itemId, input);
      // The immutable receipt confirms the command even if list refresh fails.
      rememberCatalogue(null);
      setNotice("تم إنشاء العرض المشترك دون إضافة مخزون.");
      try {
        setItems(await client.items(session, selected.id));
      } catch (e) {
        if (e instanceof ServiceError && [401, 403, 404].includes(e.status))
          setError(explain(e));
        else setError("تم إنشاء العرض، لكن تعذر تحديث الكتالوج. حدّث المتجر.");
      }
      return "confirmed";
    } catch (e) {
      if (e instanceof ServiceError && [400, 409].includes(e.status)) {
        rememberCatalogue(null);
        setError(
          e.status === 409
            ? "تغيّر الصنف أو تعارض الطلب. حدّث المتجر قبل إنشاء عرض جديد."
            : "تحقق من سعر العرض.",
        );
        if (e.status === 409)
          try {
            setItems(await client.items(session, selected.id));
          } catch {}
        return "rejected";
      }
      if (e instanceof ServiceError && [401, 403, 404].includes(e.status)) {
        setError(explain(e));
        return "unknown";
      }
      setError("تعذر تأكيد إنشاء العرض. أعد تأكيد الطلب نفسه.");
      return "unknown";
    } finally {
      setBusy(false);
    }
  }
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
      !client.context(session)
    )
      return "unknown";
    setBusy(true);
    setError("");
    setNotice("");
    setStockDetail(null);
    try {
      await client.updateItem(session, selected.id, itemId, input);
      setNotice("تم تحديث المنتج.");
      try {
        setItems(await client.items(session, selected.id));
      } catch (e) {
        if (e instanceof ServiceError && [401, 403, 404].includes(e.status))
          clearData();
        else setItems(null);
        setError(
          "تم تأكيد الحفظ، لكن تعذر تحديث الكتالوج. حدّث المتجر لقراءة النسخة الحالية.",
        );
      }
      return "confirmed";
    } catch (e) {
      if (e instanceof ServiceError && [401, 403, 404].includes(e.status)) {
        clearData();
        setError(explain(e));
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
            clearData();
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
  async function refreshSharedCatalogue(){
    if(!client||!session||!selected)throw new ServiceError(403);
    const request=++catalogueRefresh.current;
    const items=await client.items(session,selected.id);
    if(request!==catalogueRefresh.current||!isCurrentScope())return;
    setItems(items);
    setNotice("تم تحديث الكتالوج.");
  }
  return {
    refreshSharedCatalogue,
    loadStock,
    stockHistory,
    stockLocations,
    stockCounts,
    stockReceiving,
    purchases,
    purchaseBatches,
    shipments,
    createSharedOffer,
    updateCatalogItem,
  };
}
