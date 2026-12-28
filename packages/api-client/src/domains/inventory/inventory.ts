import type { ClientContext } from "../../client-context";
import { purchaseOperations } from "./inventory-purchases";
import { stockOperations } from "./inventory-stock";
import { reorderInventoryOperations } from "./reorder-alerts";
import { bundleAssemblyOperations } from "./inventory-bundles";
import { shipmentDiscrepancyOperations } from "./shipment-discrepancies";

export function inventoryOperations(context: ClientContext) {
  return {
    ...purchaseOperations(context),
    ...stockOperations(context),
    ...reorderInventoryOperations(context),
    ...bundleAssemblyOperations(context),
    ...shipmentDiscrepancyOperations(context),
  };
}
