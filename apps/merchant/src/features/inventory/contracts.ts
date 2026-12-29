import type {
  CountApprovalHistory,
  PurchaseBatch,
  PurchaseBatchInput,
  PurchaseOrderCancellationInput,
  PurchaseDeliveryRejectionInput,
  PurchaseDeliveryRejection,
  PurchaseLot,
  PurchaseOrderInput,
  PurchaseOrderProgress,
  PurchaseReceiptHistoryEntry,
  ShipmentExpiryReview,
  ShipmentLotPage,
  StockCountInput,
  StockCountReceipt,
  StockDetail,
  StockLocationBalances,
  StockLotAdjustmentInput,
  StockLotBalance,
  StockLotCountInput,
  StockLotCountPage,
  StockLotCountReceipt,
  StockMovementPage,
  StockReceipt,
  StockReceiptInput,
  StockReservationPage,
  ReportStockShipmentDiscrepancyInput,
  ReviewStockShipmentDiscrepancyInput,
  StockShipment,
  StockShipmentDiscrepancy,
  StockShipmentEvent,
  StockShipmentInput,
  StockTransferInput,
  StockTransferReceipt,
  Supplier,
  SupplierInput,
} from "@bthwani/api-client";

export type StockReceivingActions = {
  recovery: (
    itemId: number,
    stockId: string,
    branchId?: string,
  ) =>
    | StockReceiptInput
    | "unverified"
    | "different-offer"
    | "unavailable"
    | null;
  receive: (
    itemId: number,
    stockId: string,
    input: StockReceiptInput,
  ) => Promise<StockReceipt>;
};

export type StockInspection = {
  storeId: number;
  itemId: number;
  result: StockDetail | "loading" | "unavailable";
};

export type ReadStockHistory = {
  movements: (
    itemId: number,
    stockId: string,
    before: string,
  ) => Promise<StockMovementPage | null>;
  reservations: (
    itemId: number,
    stockId: string,
    before: number,
  ) => Promise<StockReservationPage | null>;
};

export type PurchaseBatchActions = {
  suppliers: (after?: string) => Promise<Supplier[]>;
  read: (before?: string) => Promise<PurchaseBatch[]>;
  recovery: () => PurchaseBatchInput | "unavailable" | null;
  submit: (input: PurchaseBatchInput) => Promise<void>;
};

export type StockLocationActions = {
  recovery: (
    itemId: number,
    stockId: string,
  ) =>
    | StockTransferInput
    | "unverified"
    | "different-offer"
    | "unavailable"
    | null;
  read: (itemId: number) => Promise<StockLocationBalances>;
  transfer: (
    itemId: number,
    stockId: string,
    input: StockTransferInput,
  ) => Promise<StockTransferReceipt>;
};

export type LotCountActions = {
  read: (
    item: number,
    stock: string,
    after?: string,
  ) => Promise<StockLotCountPage>;
  recovery: (
    item: number,
    root: string,
  ) => LotCountCommand | "unavailable" | null;
  submit: (
    root: string,
    command: LotCountCommand,
  ) => Promise<StockLotCountReceipt>;
};

export type StockCountActions = {
  history: (
    itemId: number,
    stockId: string,
    before?: string,
  ) => Promise<CountApprovalHistory | null>;
  recovery: (
    itemId: number,
    stockId: string,
  ) =>
    | StockCountInput
    | "unverified"
    | "different-offer"
    | "unavailable"
    | null;
  count: (
    itemId: number,
    stockId: string,
    input: StockCountInput,
  ) => Promise<StockCountReceipt>;
};

export type ShipmentActions = {
  read: (itemId: number, before?: string) => Promise<StockShipment[]>;
  events: (
    itemId: number,
    shipmentId: string,
    before?: string,
  ) => Promise<StockShipmentEvent[]>;
  expiry: (
    itemId: number,
    shipmentId: string,
    after?: string,
  ) => Promise<ShipmentExpiryReview>;
  lots: (
    itemId: number,
    shipmentId: string,
    after?: string,
  ) => Promise<ShipmentLotPage>;
  discrepancies: (
    itemId: number,
    shipmentId: string,
    before?: string,
  ) => Promise<StockShipmentDiscrepancy[]>;
  discrepancyRecovery: (itemId: number, stockId: string) => DiscrepancyCommand | "unavailable" | null;
  submitDiscrepancy: (command: DiscrepancyCommand) => Promise<StockShipmentDiscrepancy>;
  recovery: (
    itemId: number,
    stockId: string,
  ) => ShipmentCommand | "unavailable" | null;
  submit: (command: ShipmentCommand) => Promise<void>;
};

export type PurchaseActions = {
  unsafeRecovery: (itemId:number,root:string) => UnsafeLotStopInput | "unavailable" | null;
  stopUnsafe: (itemId:number,root:string,input:UnsafeLotStopInput) => Promise<void>;
  lotCounts: LotCountActions;
  read: (itemId: number, before?: string) => Promise<PurchaseOrderProgress[]>;
  lots: (itemId: number, before?: string) => Promise<PurchaseLot[]>;
  searchLots: (code: string, before?: string) => Promise<PurchaseLot[]>;
  lotBalances: (itemId: number, before?: string) => Promise<StockLotBalance[]>;
  lotRecovery: (
    itemId: number,
    root: string,
  ) => StockLotAdjustmentInput | "unavailable" | null;
  adjustLot: (
    itemId: number,
    root: string,
    input: StockLotAdjustmentInput,
  ) => Promise<void>;
  receipts: (
    itemId: number,
    orderId: string,
    before?: string,
  ) => Promise<PurchaseReceiptHistoryEntry[]>;
  rejections: (
    itemId: number,
    orderId: string,
    before?: string,
  ) => Promise<PurchaseDeliveryRejection[]>;
  suppliers: (after?: string) => Promise<Supplier[]>;
  recovery: (
    itemId: number,
    stockId: string,
  ) => PurchaseCommand | "unavailable" | null;
  submit: (command: PurchaseCommand) => Promise<void>;
};

export type DiscrepancyCommand = {
  storeId: number;
  itemId: number;
  stockId: string;
  shipmentId: string;
} & (
  | { kind: "report"; input: ReportStockShipmentDiscrepancyInput }
  | { kind: "review"; discrepancyId: string; input: ReviewStockShipmentDiscrepancyInput }
);

export type ShipmentCommand = {
  storeId: number;
  itemId: number;
  stockId: string;
  input: StockShipmentInput;
};

export type LotCountCommand = {
  storeId: number;
  itemId: number;
  stockId: string;
  input: StockLotCountInput;
};

export type SupplierStatusCommand = {
  requestId: string;
  supplierId: string;
  revision: string;
  active: boolean;
};
export type PurchaseCommand = {
  storeId: number;
  itemId: number;
  stockId: string;
} & (
  | { kind: "create"; input: PurchaseOrderInput }
  | {
      kind: "receive";
      orderId: string;
      input: StockReceiptInput;
      lot?: { lotCode: string; expiresOn?: string };
    }
  | {
      kind: "cancel";
      orderId: string;
      input: PurchaseOrderCancellationInput;
    }
  | {
      kind: "reject";
      orderId: string;
      input: PurchaseDeliveryRejectionInput;
    }
  | { kind: "supplier"; input: SupplierInput }
  | { kind: "supplier-status"; input: SupplierStatusCommand }
);
import type { UnsafeLotStopInput } from '@bthwani/api-client';
