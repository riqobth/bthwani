export type CommandStorage = {
  read: (key: string) => string | null;
  write: (key: string, value: string) => void;
  clear: (key: string) => void;
};

export class CommandStorageError extends Error {}

export function nativeCommandEnvironment(api: string, identity: string) {
  // Keep distinct service origins distinct in storage keys supported by SecureStore.
  return [api, identity]
    .map((raw) =>
      Array.from(new URL(raw).origin, (c) =>
        c.charCodeAt(0).toString(16).padStart(4, "0"),
      ).join(""),
    )
    .join("_");
}

// A slot retains one unresolved intent until its owner confirms or rejects it.
export function createCommandSlot<T>(opts: {
  prefix: string;
  scope: string;
  entityKey: string | number;
  storage: CommandStorage;
  environment?: string;
  validate: (value: unknown) => value is T;
  requestId: (value: T) => string;
}) {
  const key = opts.environment
    ? `${opts.prefix}native.${opts.environment}.${opts.scope}.${opts.entityKey}`
    : `${opts.prefix}${opts.scope}.${opts.entityKey}`;

  function read(): T | "unavailable" | null {
    try {
      const raw = opts.storage.read(key);
      if (raw === null) return null;
      const value: unknown = JSON.parse(raw);
      return opts.validate(value) ? value : "unavailable";
    } catch {
      return "unavailable";
    }
  }

  function write(value: T): boolean {
    try {
      if (!opts.validate(value) || read() !== null) return false;
      const raw = JSON.stringify(value);
      opts.storage.write(key, raw);
      // A command must remain recoverable before the caller sends it.
      return opts.storage.read(key) === raw;
    } catch {
      return false;
    }
  }

  function remove(requestId: string): void {
    const saved = read();
    if (
      !saved ||
      saved === "unavailable" ||
      opts.requestId(saved) !== requestId
    )
      return;
    // Failed cleanup leaves the original command available for safe replay.
    try {
      opts.storage.clear(key);
    } catch {}
  }

  return { read, write, remove };
}
