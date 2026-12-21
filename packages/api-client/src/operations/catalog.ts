import type { ClientContext } from "../client-context";
import type {
CreateSharedOfferInput,
Session,
SharedOfferReceipt,
StockTransferInput,
StockCountInput,
StockReceiptInput,
PurchaseOrderInput,
PurchaseDeliveryRejectionInput,
SupplierInput,
StockShipmentInput,
UpdateCatalogItemInput,
} from "../contracts";
import { ServiceError } from "../service-error";
import {
parseCatalogItem,
parseCatalogItems,
validateCatalogInput,
} from "../validation/catalog";
import {
isNonNilUuid,
nonnegativeMinor,
record,
storeId,
validDraftText,
} from "../validation/primitives";
import {
parseStockDetail,
parsePurchaseOrder,
parseSupplier,
parseSuppliers,
validSupplierInput,
parseStockShipment,
parseStockShipments,
parseStockShipmentEvents,
validStockShipmentInput,
parsePurchaseOrders,
validPurchaseOrderInput,
parseStockLocationBalances,
parseStockMovementPage,
parseStockReservationPage,
parseStockTransferReceipt,
parseStockCountReceipt,
parseStockReceipt,
validStockReceiptInput,
validStockCountInput,
validStockMovementCursor,
validStockTransferInput,
} from "../validation/stock";
export function catalogOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;
  return {
    suppliers:(s:Session,id:number,after?:string)=>bounded(async(signal)=>{
      if(!storeId(id)||(after!==undefined&&!isNonNilUuid(after)))throw new ServiceError(400);
      const r=await api.GET('/stores/{id}/suppliers',{signal,headers:headers(s),params:{path:{id},query:{after}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const rows=parseSuppliers(r.data);
      if(rows.some(p=>p.storeId!==id||p.id===after)||new Set(rows.map(p=>p.id)).size!==rows.length)throw new ServiceError(503);
      return rows;
    }),
    createSupplier:(s:Session,id:number,body:SupplierInput)=>bounded(async(signal)=>{
      if(!storeId(id)||!validSupplierInput(body))throw new ServiceError(400);
      const r=await api.POST('/stores/{id}/suppliers',{signal,headers:writeHeaders(s),params:{path:{id}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const out=parseSupplier(r.data);
      if(out.storeId!==id||out.requestId!==body.requestId||out.name!==body.name)throw new ServiceError(503);
      return out;
    }),
    setSupplierActive:(s:Session,id:number,supplierId:string,revision:string,active:boolean)=>bounded(async(signal)=>{
      if(!storeId(id)||!isNonNilUuid(supplierId)||typeof active!=='boolean'||!validStockMovementCursor(revision))throw new ServiceError(400);
      const r=await api.POST('/stores/{id}/suppliers/{supplierId}/status',{signal,headers:writeHeaders(s),params:{path:{id,supplierId}},body:{revision,active}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const out=parseSupplier(r.data);
      if(out.storeId!==id||out.id!==supplierId||out.active!==active)throw new ServiceError(503);
      return out;
    }),
    stockShipmentEvents:(s:Session,id:number,itemId:number,shipmentId:string,before?:string)=>bounded(async(signal)=>{
      if(!storeId(id)||!storeId(itemId)||!isNonNilUuid(shipmentId)||(before!==undefined&&!isNonNilUuid(before)))throw new ServiceError(400);
      const r=await api.GET('/stores/{id}/items/{itemId}/stock/shipments/{shipmentId}/events',{
       signal,headers:headers(s),params:{path:{id,itemId,shipmentId},query:{before}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const rows=parseStockShipmentEvents(r.data);
      if(rows.some(p=>p.requestId===before)||new Set(rows.map(p=>p.requestId)).size!==rows.length)throw new ServiceError(503);
      return rows;
    }),
    stockShipments:(s:Session,id:number,itemId:number,before?:string)=>bounded(async(signal)=>{
      if(!storeId(id)||!storeId(itemId)||(before!==undefined&&!isNonNilUuid(before)))throw new ServiceError(400);
      const r=await api.GET('/stores/{id}/items/{itemId}/stock/shipments',{signal,headers:headers(s),params:{path:{id,itemId},query:{before}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const rows=parseStockShipments(r.data);
      if(rows.some(p=>p.storeId!==id||p.itemId!==itemId||p.id===before)||new Set(rows.map(p=>p.id)).size!==rows.length)throw new ServiceError(503);
      return rows;
    }),
    recordStockShipment:(s:Session,id:number,itemId:number,body:StockShipmentInput)=>bounded(async(signal)=>{
      if(!storeId(id)||!storeId(itemId)||!validStockShipmentInput(body))throw new ServiceError(400);
      const r=await api.POST('/stores/{id}/items/{itemId}/stock/shipments',{signal,headers:writeHeaders(s),params:{path:{id,itemId}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const out=parseStockShipment(r.data);
      if(out.storeId!==id||out.itemId!==itemId||(body.action==='dispatch'?
       out.id!==body.requestId||out.stockId!==body.stockId||out.branchId!==body.branchId||out.quantity!==body.quantity||out.reference!==body.reference:
       out.id!==body.shipmentId))throw new ServiceError(503);
      return out;
    }),
    purchaseOrders:(s:Session,id:number,itemId:number,before?:string)=>bounded(async(signal)=>{
      if(!storeId(id)||!storeId(itemId)||(before!==undefined&&!isNonNilUuid(before)))throw new ServiceError(400);
      const r=await api.GET('/stores/{id}/items/{itemId}/purchase-orders',{signal,headers:headers(s),params:{path:{id,itemId},query:{before}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const rows=parsePurchaseOrders(r.data);
      if(rows.some(p=>p.storeId!==id||p.itemId!==itemId||p.id===before)||new Set(rows.map(p=>p.id)).size!==rows.length)throw new ServiceError(503);
      return rows;
    }),
    createPurchaseOrder:(s:Session,id:number,itemId:number,body:PurchaseOrderInput)=>bounded(async(signal)=>{
      if(!storeId(id)||!storeId(itemId)||!validPurchaseOrderInput(body))throw new ServiceError(400);
      const r=await api.POST('/stores/{id}/items/{itemId}/purchase-orders',{signal,headers:writeHeaders(s),params:{path:{id,itemId}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const order=parsePurchaseOrder(r.data);
      if(order.storeId!==id||order.itemId!==itemId||order.requestId!==body.requestId||order.supplier!==body.supplier||order.quantity!==body.quantity||order.supplierId!==body.supplierId)throw new ServiceError(503);
      return order;
    }),
    purchaseDeliveryRejections:(s:Session,id:number,itemId:number,orderId:string,before?:string)=>bounded(async signal=>{
      if(!storeId(id)||!storeId(itemId)||!isNonNilUuid(orderId)||(before!==undefined&&!isNonNilUuid(before)))throw new ServiceError(400);
      const r=await api.GET('/stores/{id}/items/{itemId}/purchase-orders/{orderId}/rejections',{
       signal,headers:headers(s),params:{path:{id,itemId,orderId},query:{before}}});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      if(!Array.isArray(r.data)||r.data.length>100||r.data.some(v=>!validRejection(v)||v.orderId!==orderId||v.requestId===before)||
       new Set(r.data.map(v=>v.requestId)).size!==r.data.length)throw new ServiceError(503);
      return r.data;
    }),
    rejectPurchaseDelivery:(s:Session,id:number,itemId:number,orderId:string,body:PurchaseDeliveryRejectionInput)=>bounded(async signal=>{
      if(!storeId(id)||!storeId(itemId)||!isNonNilUuid(orderId)||!validRejectionInput(body))throw new ServiceError(400);
      const r=await api.POST('/stores/{id}/items/{itemId}/purchase-orders/{orderId}/rejections',{
       signal,headers:writeHeaders(s),params:{path:{id,itemId,orderId}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const out=r.data;
      if(!validRejection(out)||out.orderId!==orderId||out.requestId!==body.requestId||out.stockId!==body.stockId||
       out.quantity!==body.quantity||out.reference!==body.reference||out.reason!==body.reason)throw new ServiceError(503);
      return out;
    }),
    cancelPurchaseOrder:(s:Session,id:number,itemId:number,orderId:string,body:{requestId:string;stockId:string;quantity:number})=>bounded(async(signal)=>{
      if(!storeId(id)||!storeId(itemId)||!isNonNilUuid(orderId)||!record(body)||Object.keys(body).length!==3||
        !isNonNilUuid(body.requestId)||!isNonNilUuid(body.stockId)||!Number.isInteger(body.quantity)||
        body.quantity<1||body.quantity>2147483647)throw new ServiceError(400);
      const r=await api.POST('/stores/{id}/items/{itemId}/purchase-orders/{orderId}/cancel',{
        signal,headers:writeHeaders(s),params:{path:{id,itemId,orderId}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const out=r.data;
      if(!record(out)||Object.keys(out).length!==5||out.requestId!==body.requestId||out.orderId!==orderId||out.stockId!==body.stockId||
        out.cancelled!==body.quantity||typeof out.recordedAt!=='string'||
        !Number.isFinite(Date.parse(out.recordedAt)))throw new ServiceError(503);
      return out;
    }),
    receivePurchaseOrder:(s:Session,id:number,itemId:number,orderId:string,body:StockReceiptInput)=>bounded(async(signal)=>{
      if(!storeId(id)||!storeId(itemId)||!isNonNilUuid(orderId)||!validStockReceiptInput(body))throw new ServiceError(400);
      const r=await api.POST('/stores/{id}/items/{itemId}/purchase-orders/{orderId}/receipts',{
       signal,headers:writeHeaders(s),params:{path:{id,itemId,orderId}},body});
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const receipt=parseStockReceipt(r.data);
      if(receipt.storeId!==id||receipt.itemId!==itemId||receipt.requestId!==body.requestId||receipt.stockId!==body.stockId||
       receipt.branchId!==body.branchId||receipt.quantity!==body.quantity||receipt.reference!==body.reference)throw new ServiceError(503);
      return receipt;
    }),
    items: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/items", {
          signal,
          headers: headers(s),
          params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const rows = parseCatalogItems(r.data);
        if (rows.some((item) => item.storeId !== id))
          throw new ServiceError(503);
        return rows;
      }),
    stockDetail: (s: Session, id: number, itemId: number) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/items/{itemId}/stock", {
          signal,
          headers: headers(s),
          params: { path: { id, itemId } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const detail = parseStockDetail(r.data);
        if (detail.storeId !== id || detail.itemId !== itemId)
          throw new ServiceError(503);
        return detail;
      }),
    stockMovements: (
      s: Session,
      id: number,
      itemId: number,
      stockId: string,
      before: string,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !storeId(itemId) ||
          !isNonNilUuid(stockId) ||
          !validStockMovementCursor(before)
        )
          throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/items/{itemId}/stock/movements", {
          signal,
          headers: headers(s),
          params: { path: { id, itemId }, query: { before } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const page = parseStockMovementPage(r.data, before);
        if (
          page.storeId !== id ||
          page.itemId !== itemId ||
          page.stockId !== stockId
        )
          throw new ServiceError(503);
        return page;
      }),
    stockReservations: (
      s: Session,
      id: number,
      itemId: number,
      stockId: string,
      before: number,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !storeId(itemId) ||
          !isNonNilUuid(stockId) ||
          !storeId(before)
        )
          throw new ServiceError(400);
        const r = await api.GET(
          "/stores/{id}/items/{itemId}/stock/reservations",
          {
            signal,
            headers: headers(s),
            params: { path: { id, itemId }, query: { before: String(before) } },
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const page = parseStockReservationPage(r.data, before);
        if (
          page.storeId !== id ||
          page.itemId !== itemId ||
          page.stockId !== stockId
        )
          throw new ServiceError(503);
        return page;
      }),
    stockLocations: (s: Session, id: number, itemId: number) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/items/{itemId}/stock/locations", {
          signal,
          headers: headers(s),
          params: { path: { id, itemId } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const current = parseStockLocationBalances(r.data);
        if (current.storeId !== id || current.itemId !== itemId)
          throw new ServiceError(503);
        return current;
      }),
    receiveStock:(s:Session,id:number,itemId:number,body:StockReceiptInput)=>bounded(async(signal)=>{
      if(!storeId(id)||!storeId(itemId)||!validStockReceiptInput(body))throw new ServiceError(400);
      const r=await api.POST('/stores/{id}/items/{itemId}/stock/receipts',{
        signal,headers:writeHeaders(s),params:{path:{id,itemId}},body
      });
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const receipt=parseStockReceipt(r.data);
      if(receipt.storeId!==id||receipt.itemId!==itemId||receipt.requestId!==body.requestId||
        receipt.stockId!==body.stockId||receipt.branchId!==body.branchId||receipt.quantity!==body.quantity||receipt.reference!==body.reference)
        throw new ServiceError(503);
      return receipt;
    }),
    countStock:(s:Session,id:number,itemId:number,body:StockCountInput)=>bounded(async(signal)=>{
      if(!storeId(id)||!storeId(itemId)||!validStockCountInput(body))throw new ServiceError(400);
      const r=await api.POST('/stores/{id}/items/{itemId}/stock/count',{
        signal,headers:writeHeaders(s),params:{path:{id,itemId}},body
      });
      if(!r.response.ok)throw new ServiceError(r.response.status);
      const receipt=parseStockCountReceipt(r.data);
      if(receipt.storeId!==id||receipt.itemId!==itemId||receipt.requestId!==body.requestId||
        receipt.stockId!==body.stockId||receipt.branchId!==body.branchId||receipt.expectedMovement!==body.expectedMovement||
        receipt.physicalQty!==body.physicalQty)throw new ServiceError(503);
      return receipt;
    }),
    transferStock: (
      s: Session,
      id: number,
      itemId: number,
      stockId: string,
      body: StockTransferInput,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !storeId(itemId) ||
          !isNonNilUuid(stockId) ||
          !validStockTransferInput(body)
        )
          throw new ServiceError(400);
        const r = await api.POST(
          "/stores/{id}/items/{itemId}/stock/locations",
          {
            signal,
            headers: writeHeaders(s),
            params: { path: { id, itemId } },
            body,
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const receipt = parseStockTransferReceipt(r.data);
        if (
          receipt.storeId !== id ||
          receipt.itemId !== itemId ||
          receipt.stockId !== stockId ||
          receipt.requestId !== body.requestId ||
          receipt.branchId !== body.branchId ||
          receipt.direction !== body.direction ||
          receipt.quantity !== body.quantity
        )
          throw new ServiceError(503);
        return receipt;
      }),
    createSharedOffer: (
      s: Session,
      id: number,
      itemId: number,
      body: CreateSharedOfferInput,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !storeId(itemId) ||
          !isNonNilUuid(body.requestId) ||
          !nonnegativeMinor(body.priceMinor) ||
          typeof body.currency !== "string" ||
          !/^[A-Z]{3}$/.test(body.currency) ||
          typeof body.sourceRevision !== "string" ||
          !/^[1-9][0-9]{0,18}$/.test(body.sourceRevision) ||
          typeof body.available !== "boolean"
        )
          throw new ServiceError(400);
        const r = await api.POST("/stores/{id}/items/{itemId}/shared-offers", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, itemId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const v: unknown = r.data;
        if (
          !record(v) ||
          Object.keys(v).length !== 8 ||
          v.storeId !== id ||
          v.sourceItemId !== itemId ||
          !storeId(v.itemId) ||
          v.itemId === itemId ||
          v.requestId !== body.requestId ||
          v.sourceRevision !== body.sourceRevision ||
          v.priceMinor !== body.priceMinor ||
          v.currency !== body.currency ||
          v.available !== body.available
        )
          throw new ServiceError(503);
        return v as unknown as SharedOfferReceipt;
      }),
    updateItem: (
      s: Session,
      id: number,
      itemId: number,
      body: UpdateCatalogItemInput,
    ) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId)) throw new ServiceError(400);
        validateCatalogInput(body);
        const r = await api.PUT("/stores/{id}/items/{itemId}", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, itemId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseCatalogItem(r.data);
        if (
          saved.id !== itemId ||
          saved.storeId !== id ||
          saved.revision === body.revision ||
          saved.title !== body.title ||
          saved.unit !== body.unit ||
          saved.priceMinor !== body.priceMinor ||
          saved.currency !== body.currency ||
          saved.stockQty !== body.stockQty ||
          saved.available !== body.available
        )
          throw new ServiceError(503);
        return saved;
      }),
  };
}

function rejectionText(v:unknown,max:number):v is string{
 return typeof v==='string'&&v.length>0&&Array.from(v).length<=max&&v.trim()===v&&validDraftText(v);
}
export function validRejectionInput(v:unknown):v is PurchaseDeliveryRejectionInput{
 return record(v)&&Object.keys(v).length===5&&isNonNilUuid(v.requestId)&&isNonNilUuid(v.stockId)&&
  typeof v.quantity==='number'&&Number.isSafeInteger(v.quantity)&&v.quantity>0&&v.quantity<=2147483647&&
  rejectionText(v.reference,120)&&rejectionText(v.reason,240);
}
function validRejection(v:unknown):v is import('../contracts').PurchaseDeliveryRejection{
 if(!record(v)||Object.keys(v).length!==7||!isNonNilUuid(v.orderId)||typeof v.recordedAt!=='string'||!Number.isFinite(Date.parse(v.recordedAt)))return false;
 const {orderId:_orderId,recordedAt:_recordedAt,...input}=v;
 return validRejectionInput(input);
}
