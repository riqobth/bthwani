export type SubscriptionFeatureKind = "metered" | "capacity" | "toggle";

export type SubscriptionFeatureEntitlement = {
  featureCode: string;
  kind: SubscriptionFeatureKind;
  available: boolean;
  freeQuota: number | null;
  usedCount: number;
  overageRateBps: number | null;
  overageUnitMinor: number | null;
  overageCurrency: string | null;
};

export type SubscriptionFeatureEvaluation = {
  remaining: number | null;
  overageUnits: number;
  nextUnitBillable: boolean;
  projectedOverageMinor: bigint | null;
  projectedOverageCurrency: string | null;
};

const featureCodePattern = /^[a-z0-9][a-z0-9_-]*$/;
const currencyPattern = /^(?:[A-Z]{3}|YER-SANAA|YER-ADEN)$/;
const kinds = new Set<string>(["metered", "capacity", "toggle"]);

function isSafeNonNegativeInt(v: unknown): v is number {
  return typeof v === "number" && Number.isSafeInteger(v) && v >= 0;
}

export function parseSubscriptionFeatureEntitlement(
  value: unknown,
): SubscriptionFeatureEntitlement {
  if (value === null || typeof value !== "object" || Array.isArray(value)) {
    throw new Error("Invalid feature entitlement object");
  }
  const v = value as Record<string, unknown>;
  if (
    typeof v.featureCode !== "string" ||
    v.featureCode.length < 2 ||
    v.featureCode.length > 64 ||
    !featureCodePattern.test(v.featureCode)
  ) {
    throw new Error("Invalid featureCode");
  }
  if (typeof v.kind !== "string" || !kinds.has(v.kind)) {
    throw new Error("Invalid feature kind");
  }
  if (typeof v.available !== "boolean") {
    throw new Error("Invalid available flag");
  }
  if (v.freeQuota !== null && !isSafeNonNegativeInt(v.freeQuota)) {
    throw new Error("Invalid freeQuota");
  }
  if (!isSafeNonNegativeInt(v.usedCount)) {
    throw new Error("Invalid usedCount");
  }
  if (
    v.overageRateBps !== null &&
    (!isSafeNonNegativeInt(v.overageRateBps) || v.overageRateBps > 10000)
  ) {
    throw new Error("Invalid overageRateBps");
  }
  if (v.overageUnitMinor !== null && !isSafeNonNegativeInt(v.overageUnitMinor)) {
    throw new Error("Invalid overageUnitMinor");
  }
  if (
    v.overageCurrency !== null &&
    (typeof v.overageCurrency !== "string" || !currencyPattern.test(v.overageCurrency))
  ) {
    throw new Error("Invalid overageCurrency");
  }
  if ((v.overageUnitMinor === null) !== (v.overageCurrency === null)) {
    throw new Error("overageUnitMinor and overageCurrency must be paired");
  }
  if (
    v.kind === "toggle" &&
    (v.freeQuota !== null ||
      v.usedCount !== 0 ||
      v.overageRateBps !== null ||
      v.overageUnitMinor !== null ||
      v.overageCurrency !== null)
  ) {
    throw new Error("toggle features cannot define quotas or overages");
  }
  if (
    v.kind === "capacity" &&
    (v.overageRateBps !== null ||
      v.overageUnitMinor !== null ||
      v.overageCurrency !== null)
  ) {
    throw new Error("capacity features cannot define overages");
  }
  return {
    featureCode: v.featureCode,
    kind: v.kind as SubscriptionFeatureKind,
    available: v.available,
    freeQuota: v.freeQuota,
    usedCount: v.usedCount,
    overageRateBps: v.overageRateBps,
    overageUnitMinor: v.overageUnitMinor,
    overageCurrency: v.overageCurrency,
  };
}

/** Pure exact-integer evaluation of remaining quota and projected overage charge. */
export function evaluateSubscriptionFeatureUsage(
  feature: SubscriptionFeatureEntitlement,
): SubscriptionFeatureEvaluation {
  if (feature.kind === "toggle" || feature.freeQuota === null) {
    return {
      remaining: null,
      overageUnits: 0,
      nextUnitBillable: false,
      projectedOverageMinor: null,
      projectedOverageCurrency: null,
    };
  }
  const remaining = Math.max(0, feature.freeQuota - feature.usedCount);
  const overageUnits = Math.max(0, feature.usedCount - feature.freeQuota);
  const nextUnitBillable =
    feature.kind === "metered" && feature.usedCount >= feature.freeQuota;
  const projectedOverageMinor =
    feature.kind === "metered" &&
    feature.overageUnitMinor !== null &&
    feature.overageCurrency !== null
      ? BigInt(overageUnits) * BigInt(feature.overageUnitMinor)
      : null;
  return {
    remaining,
    overageUnits,
    nextUnitBillable,
    projectedOverageMinor,
    projectedOverageCurrency:
      projectedOverageMinor !== null ? feature.overageCurrency : null,
  };
}
