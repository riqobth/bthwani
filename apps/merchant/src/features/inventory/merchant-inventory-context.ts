import type {
  CatalogItem,
  productClient,
  Session,
  Store,
} from "@bthwani/api-client";
import type { Dispatch, SetStateAction } from "react";
import type { StockInspection } from "./contracts";

export type MerchantClient = ReturnType<typeof productClient>;
export type MerchantInventoryOptions = {
  client: MerchantClient | null;
  session: Session | null;
  selected: Store | null;
  busy: boolean;
  logoutPending: boolean;
  isWeb: boolean;
  nativeApi: string | undefined;
  nativeIdentity: string | undefined;
  stockDetail: StockInspection | null;
  setBusy: (value: boolean) => void;
  setError: (value: string) => void;
  setItems: (items: CatalogItem[] | null) => void;
  setStockDetail: Dispatch<SetStateAction<StockInspection | null>>;
  explain: (error: unknown) => string;
  isCurrentScope: () => boolean;
};
