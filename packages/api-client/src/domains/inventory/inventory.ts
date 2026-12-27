import type { ClientContext } from "../../client-context";
import { purchaseOperations } from "./inventory-purchases";
import { stockOperations } from "./inventory-stock";
import { bundleAssemblyOperations } from "./inventory-bundles";

export function inventoryOperations(context: ClientContext) {
  return {
    ...purchaseOperations(context),
    ...stockOperations(context),
    ...bundleAssemblyOperations(context),
  };
}
