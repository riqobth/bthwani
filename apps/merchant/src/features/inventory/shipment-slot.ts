import { validStockShipmentInput, type StockShipmentInput } from '@bthwani/api-client';
import { createCommandSlot } from '../command-slot';
import type { StockTransferStorage } from './stock-transfer-slot';

export type ShipmentCommand = { storeId: number; itemId: number; stockId: string; input: StockShipmentInput };
function isShipment(value: unknown, stockId: string): value is ShipmentCommand {
  const v = value as ShipmentCommand;
  return (
    !!v &&
    typeof v === 'object' &&
    Object.keys(v).length === 4 &&
    Number.isSafeInteger(v.storeId) &&
    v.storeId > 0 &&
    Number.isSafeInteger(v.itemId) &&
    v.itemId > 0 &&
    v.stockId === stockId &&
    validStockShipmentInput(v.input) &&
    (v.input.action !== 'dispatch' || v.input.stockId === v.stockId)
  );
}
export function shipmentSlot(scope: string, stockId: string, storage: StockTransferStorage, environment?: string) {
  return createCommandSlot<ShipmentCommand>({
    prefix: 'bthwani.merchant.stock-shipment.v1.',
    scope,
    entityKey: stockId,
    storage,
    environment,
    validate: (v): v is ShipmentCommand => isShipment(v, stockId),
    requestId: (v) => v.input.requestId,
  });
}
