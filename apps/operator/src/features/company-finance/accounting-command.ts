// Persist only an opaque command ID and a digest. Financial details stay in the form.
type Checkpoint = { id: string; digest: string };
type StoragePort = Pick<Storage, "getItem" | "setItem" | "removeItem">;
type Lock = <T>(key: string, action: () => T) => Promise<T>;

export class AccountingCommandPending extends Error {
  constructor() {
    super("توجد محاولة مالية غير مؤكدة ببيانات مختلفة. أعد البيانات السابقة أو راجع القيد قبل إغلاق المحاولة.");
  }
}

export function accountingCommandKey(scope: string, operation: string): string {
  if (!/^[a-f0-9]{64}$/.test(scope) || !/^[a-z0-9_-]+$/.test(operation)) {
    throw new Error("تعذر التحقق من حساب المشغل.");
  }
  return `bthwani.company.accounting.v1.${scope}.${operation}`;
}

function read(storage: StoragePort, key: string): Checkpoint | null {
  const raw = storage.getItem(key);
  if (!raw) return null;
  const item = JSON.parse(raw) as Partial<Checkpoint>;
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(item.id ?? "") ||
      !/^[a-f0-9]{64}$/.test(item.digest ?? "")) throw new Error("تعذر قراءة المحاولة المالية المعلقة.");
  return item as Checkpoint;
}

export async function runAccountingCommand<T>(
  scope: string, operation: string, payload: unknown, send: (id: string) => Promise<T>,
  ports: { storage: StoragePort; lock: Lock; digest: (value: string) => Promise<string>; id: () => string },
): Promise<T> {
  const key = accountingCommandKey(scope, operation);
  const digest = await ports.digest(JSON.stringify(payload));
  const checkpoint = await ports.lock(key, () => {
    const prior = read(ports.storage, key);
    if (prior && prior.digest !== digest) throw new AccountingCommandPending();
    if (prior) return prior;
    const next = { id: ports.id(), digest };
    ports.storage.setItem(key, JSON.stringify(next));
    return next;
  });
  // A failed send leaves the checkpoint in place for a safe retry.
  const result = await send(checkpoint.id);
  await clearAccountingCommand(key, checkpoint.id, ports.storage, ports.lock);
  return result;
}

export async function clearAccountingCommand(key: string, id: string, storage: StoragePort, lock: Lock) {
  await lock(key, () => {
    if (read(storage, key)?.id === id) storage.removeItem(key);
  });
}

export function browserAccountingPorts() {
  if (!navigator.locks || !crypto.subtle) throw new Error("تعذر حفظ محاولة مالية آمنة في هذا المتصفح.");
  return {
    storage: localStorage,
    lock: <T>(key: string, action: () => T): Promise<T> => navigator.locks.request(key, action),
    digest: async (value: string) => {
      const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
      return Array.from(new Uint8Array(hash), b => b.toString(16).padStart(2, "0")).join("");
    },
    id: () => crypto.randomUUID(),
  };
}

export function pendingAccountingCommands(scope: string, storage: StoragePort & Pick<Storage, "length" | "key">) {
  const prefix = accountingCommandKey(scope, "entry").slice(0, -"entry".length);
  const result: { key: string; id: string; operation: string }[] = [];
  for (let i = 0; i < storage.length; i++) {
    const key = storage.key(i);
    if (!key?.startsWith(prefix)) continue;
    const checkpoint = read(storage, key);
    if (checkpoint) result.push({ key, id: checkpoint.id, operation: key.slice(prefix.length) });
  }
  return result;
}
