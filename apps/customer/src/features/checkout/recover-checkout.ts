// A missing receipt can mean that the original request is still committing.
// Only read its result here. Leave an unresolved attempt available for recovery.
export async function recoverCheckoutReceipt<T>(
 read: (timeoutMs: number) => Promise<T | null>,
): Promise<T | null> {
 for (const delay of [0, 400, 1000]) {
  if (delay) await new Promise(resolve => setTimeout(resolve, delay));
  const receipt = await read(2500).catch(() => null);
  if (receipt) return receipt;
 }
 return null;
}
