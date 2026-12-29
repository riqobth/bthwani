export const cancellationFields = [
  {key: 'customerPending', label: 'إلغاء العميل قبل قبول المتجر'},
  {key: 'customerAccepted', label: 'إلغاء العميل بعد قبول المتجر'},
  {key: 'customerReady', label: 'إلغاء العميل بعد جاهزية الطلب'},
  {key: 'merchantRejectPending', label: 'رفض المتجر للطلب قبل قبوله'},
] as const;

export type CancellationChoices = Record<typeof cancellationFields[number]['key'], boolean>;
export type CancellationCommand = CancellationChoices & {requestId: string; expectedVersion: number};

export function validCancellationCommand(value: unknown): value is CancellationCommand {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false;
  const c = value as Record<string, unknown>;
  return Object.keys(c).length === 6 && typeof c.requestId === 'string' &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(c.requestId) &&
    c.requestId !== '00000000-0000-0000-0000-000000000000' &&
    Number.isSafeInteger(c.expectedVersion) && Number(c.expectedVersion) >= 0 &&
    Number(c.expectedVersion) < Number.MAX_SAFE_INTEGER &&
    cancellationFields.every(({key}) => typeof c[key] === 'boolean');
}

export function matchesCancellationReceipt(
  command: CancellationCommand, receipt: CancellationChoices & {version: number},
) {
  return Number.isSafeInteger(receipt.version) && receipt.version > command.expectedVersion &&
    cancellationFields.every(({key}) => receipt[key] === command[key]);
}

export const cancellationCheckpointPrefix = (scope: string) => `bthwani.store-cancellation.v1.${scope}.`;

export function savedCancellationCommands(scope: string): CancellationCommand[] {
  const start = cancellationCheckpointPrefix(scope);
  const result: CancellationCommand[] = [];
  for (let i = 0; i < localStorage.length; i++) {
    const key = localStorage.key(i);
    if (!key?.startsWith(start)) continue;
    const value: unknown = JSON.parse(localStorage.getItem(key) ?? 'null');
    if (!validCancellationCommand(value) || key !== start + value.requestId) throw new Error('Invalid checkpoint');
    result.push(value);
  }
  return result;
}

export function saveCancellationCommand(scope: string, command: CancellationCommand) {
  if (!validCancellationCommand(command)) throw new Error('Invalid command');
  if (savedCancellationCommands(scope).some(c => JSON.stringify(c) !== JSON.stringify(command))) {
    throw new Error('Unresolved publication');
  }
  const key = cancellationCheckpointPrefix(scope) + command.requestId;
  const raw = JSON.stringify(command);
  localStorage.setItem(key, raw);
  if (localStorage.getItem(key) !== raw) throw new Error('Checkpoint unavailable');
}

export function removeCancellationCommand(scope: string, command: CancellationCommand) {
  const key = cancellationCheckpointPrefix(scope) + command.requestId;
  const raw = localStorage.getItem(key);
  if (raw !== null && raw !== JSON.stringify(command)) throw new Error('Checkpoint changed');
  localStorage.removeItem(key);
}
