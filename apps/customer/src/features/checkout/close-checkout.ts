// Closure and order creation use the same server lock. A receipt read after
// closure includes any order that committed before the attempt was closed.
export async function closeAndReadCheckout<T>(
 close: () => Promise<void>,
 read: () => Promise<T | null>,
): Promise<{ verified: true; receipt: T | null } | { verified: false; receipt: null }> {
 await close();
 try { return { verified: true, receipt: await read() }; }
 catch { return { verified: false, receipt: null }; }
}
