import { isNonNilUuid, validDraftText } from "../../validation/primitives";

export const integer = (v: unknown, min: number, max: number): v is number =>
  typeof v === 'number' && Number.isSafeInteger(v) && v >= min && v <= max;

export const quantity = (v: unknown): v is number => integer(v, 1, 2147483647);

export const lowerUuid = (v: unknown): v is string => isNonNilUuid(v) && v === v.toLowerCase();

export function validLotCode(v: unknown): v is string {
  return typeof v === 'string' && !!v && v.trim() === v && Array.from(v).length <= 80 && validDraftText(v);
}
