import type { ParcelPolicy, PublishParcelPolicyInput } from '@bthwani/api-client';

export const parcelItems = ['documents','food','electronics','clothing','other'] as const;
export const parcelSizes = ['small','medium','large','oversized'] as const;
export const parcelReturnReasons = ['recipient_unavailable','invalid_address','recipient_refused','damaged','other'] as const;
type Item = typeof parcelItems[number];
type Size = typeof parcelSizes[number];
type Reason = typeof parcelReturnReasons[number];

export type ParcelPolicyDraft = {
  version: number;
  items: Item[];
  sizes: Size[];
  weight: string;
  allowFragile: boolean;
  reasons: Reason[];
};

export function policyDraft(policy: ParcelPolicy | null): ParcelPolicyDraft {
  return policy ? {
    version: policy.version,
    items: [...policy.allowedItemTypes],
    sizes: [...policy.allowedSizeClasses],
    weight: (policy.maxWeightGrams / 1000).toFixed(3).replace(/0+$/, '').replace(/\.$/, ''),
    allowFragile: policy.allowFragile,
    reasons: [...policy.returnReasons],
  } : {version:0, items:[], sizes:[], weight:'', allowFragile:true, reasons:[]};
}

// Parse kilograms exactly to grams. Arabic and Persian digits are accepted.
export function parcelWeightGrams(input: string): number | null {
  const text = input.trim()
    .replace(/[٠-٩]/g, n => String(n.charCodeAt(0)-0x660))
    .replace(/[۰-۹]/g, n => String(n.charCodeAt(0)-0x6f0))
    .replace(/[٫،,]/g, '.');
  if (!/^\d{1,3}(?:\.\d{1,3})?$/.test(text)) return null;
  const [whole, fraction=''] = text.split('.');
  const grams = Number(whole)*1000 + Number(fraction.padEnd(3,'0'));
  return grams>=1 && grams<=500000 ? grams : null;
}

function choices<T extends string>(value: unknown, allowed: readonly T[], required: boolean): value is T[] {
  return Array.isArray(value) && (!required || value.length>0) &&
    value.every(v => typeof v==='string' && allowed.includes(v as T)) &&
    new Set(value).size===value.length;
}

export function policyInput(draft: ParcelPolicyDraft, requestId: string): PublishParcelPolicyInput | null {
  const weight = parcelWeightGrams(draft.weight);
  if (!Number.isSafeInteger(draft.version) || draft.version<0 || draft.version>=Number.MAX_SAFE_INTEGER ||
    !choices(draft.items,parcelItems,true) || !choices(draft.sizes,parcelSizes,true) ||
    !choices(draft.reasons,parcelReturnReasons,false) || weight===null) return null;
  return {
    requestId, expectedVersion:draft.version,
    allowedItemTypes:[...draft.items].sort((a,b)=>a.localeCompare(b)),
    allowedSizeClasses:[...draft.sizes].sort((a,b)=>a.localeCompare(b)),
    maxWeightGrams:weight, allowFragile:draft.allowFragile, returnReasons:[...draft.reasons].sort((a,b)=>a.localeCompare(b)),
  };
}

export function validPolicyCheckpoint(value: unknown): value is PublishParcelPolicyInput {
  if (!value || typeof value!=='object' || Array.isArray(value)) return false;
  const v=value as Record<string,unknown>;
  return Object.keys(v).length===7 && typeof v.requestId==='string' &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v.requestId) &&
    v.requestId!=='00000000-0000-0000-0000-000000000000' &&
    typeof v.expectedVersion==='number' && Number.isSafeInteger(v.expectedVersion) &&
    v.expectedVersion>=0 && v.expectedVersion<Number.MAX_SAFE_INTEGER &&
    choices(v.allowedItemTypes,parcelItems,true) && choices(v.allowedSizeClasses,parcelSizes,true) &&
    typeof v.maxWeightGrams==='number' && Number.isInteger(v.maxWeightGrams) &&
    v.maxWeightGrams>=1 && v.maxWeightGrams<=500000 && typeof v.allowFragile==='boolean' &&
    choices(v.returnReasons,parcelReturnReasons,false);
}

export function matchesPublishedPolicy(policy: ParcelPolicy, input: PublishParcelPolicyInput): boolean {
  const same=(a:string[], b:string[]) => JSON.stringify([...a].sort())===JSON.stringify([...b].sort());
  return policy.version>input.expectedVersion && policy.maxWeightGrams===input.maxWeightGrams &&
    policy.allowFragile===input.allowFragile && same(policy.allowedItemTypes,input.allowedItemTypes) &&
    same(policy.allowedSizeClasses,input.allowedSizeClasses) &&
    same(policy.returnReasons,input.returnReasons);
}
