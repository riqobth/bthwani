import type { ClassifiedListingFilters } from "@bthwani/api-client";

export type ClassifiedPriceFilterDraft = {
  minimum: string;
  maximum: string;
  currency: string;
};

export function parseClassifiedPriceFilters(
  draft: ClassifiedPriceFilterDraft,
  parseMoney: (value: string, currency: string) => number | null,
): {
  filters?: Pick<ClassifiedListingFilters, "minPrice" | "maxPrice" | "currency">;
  error?: string;
} {
  const minimumText = draft.minimum.trim();
  const maximumText = draft.maximum.trim();
  const currency = draft.currency.trim().toUpperCase();
  if (!minimumText && !maximumText) return { filters: {} };
  if (!/^[A-Z]{3}$/.test(currency)) {
    return { error: "أدخل رمز عملة من ثلاثة أحرف مثل YER." };
  }

  const minPrice = minimumText ? parseMoney(minimumText, currency) : null;
  const maxPrice = maximumText ? parseMoney(maximumText, currency) : null;
  if ((minimumText && minPrice === null) || (maximumText && maxPrice === null)) {
    return { error: "أدخل نطاقًا سعريًا صالحًا ودقيقًا لهذه العملة." };
  }
  if (minPrice !== null && maxPrice !== null && minPrice > maxPrice) {
    return { error: "يجب ألا يتجاوز الحد الأدنى الحد الأعلى." };
  }

  return {
    filters: {
      ...(minPrice === null ? {} : { minPrice }),
      ...(maxPrice === null ? {} : { maxPrice }),
      currency,
    },
  };
}
