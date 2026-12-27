export function integer(value: number, min: number, max: number) {
  if (!Number.isSafeInteger(value) || value < min || value > max) throw new Error('قيمة خارج النطاق المسموح');
  return value;
}
