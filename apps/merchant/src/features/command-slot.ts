import type { StockTransferStorage } from './inventory/stock-transfer-slot';

export function createCommandSlot<T>(opts: {
  prefix: string;
  scope: string;
  entityKey: string | number;
  storage: StockTransferStorage;
  environment?: string;
  validate: (value: unknown) => value is T;
  requestId: (value: T) => string;
  requireEmpty?: boolean;
}) {
  const key = opts.environment
    ? `${opts.prefix}native.${opts.environment}.${opts.scope}.${opts.entityKey}`
    : `${opts.prefix}${opts.scope}.${opts.entityKey}`;

  function read(): T | 'unavailable' | null {
    try {
      const raw = opts.storage.read(key);
      if (!raw) return null;
      const value: unknown = JSON.parse(raw);
      return opts.validate(value) ? value : 'unavailable';
    } catch {
      return 'unavailable';
    }
  }

  function write(value: T): boolean {
    try {
      if ((opts.requireEmpty && read() !== null) || !opts.validate(value)) return false;
      opts.storage.write(key, JSON.stringify(value));
      return true;
    } catch {
      return false;
    }
  }

  function remove(requestId: string): void {
    const saved = read();
    if (!saved || saved === 'unavailable' || opts.requestId(saved) !== requestId) return;
    try {
      opts.storage.clear(key);
    } catch {}
  }

  return { read, write, remove };
}
