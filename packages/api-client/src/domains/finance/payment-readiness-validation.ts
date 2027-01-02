import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import { record, validCurrencyCode } from "../../validation/primitives";

type CheckoutReadiness = components["schemas"]["StoreCheckoutPaymentReadiness"];
type MerchantReadiness = components["schemas"]["MerchantStoreAgreementReadiness"];

// Reject mismatched or overbroad responses before presenting payment eligibility.
export function parseCheckoutPaymentReadiness(value: unknown, storeId: number, currency: string): CheckoutReadiness {
  if (!record(value) || Array.isArray(value) || Object.keys(value).length !== 3 ||
      value.storeId !== storeId || value.currency !== currency || !validCurrencyCode(value.currency) ||
      (value.state !== "wallet" && value.state !== "cash" && value.state !== "pickup_cash" && value.state !== "pickup_choice" && value.state !== "mixed" && value.state !== "choice" && value.state !== "agreement_gap")) {
    throw new ServiceError(503);
  }
  return { storeId, currency, state: value.state };
}

export function parseMerchantStoreAgreementReadiness(value: unknown, storeId: number): MerchantReadiness {
  if (!record(value) || Array.isArray(value) || Object.keys(value).length !== 2 || value.storeId !== storeId ||
      !Array.isArray(value.gapCurrencies) || value.gapCurrencies.length > 17576 ||
      value.gapCurrencies.some((currency, index, all) =>
        !validCurrencyCode(currency) || (index > 0 && String(all[index - 1]) >= currency))) {
    throw new ServiceError(503);
  }
  return { storeId, gapCurrencies: [...value.gapCurrencies] as string[] };
}
