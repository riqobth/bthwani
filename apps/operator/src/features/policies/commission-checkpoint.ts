import type { SetStoreCommissionPolicyInput } from '@bthwani/api-client';

export type CommissionCheckpoint = SetStoreCommissionPolicyInput & {storeId: number};
const scopePattern = /^[a-f0-9]{64}$/;
const uuidPattern = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/;

function prefix(scope: string, archived = false) {
  if (!scopePattern.test(scope)) throw new Error('Invalid account scope');
  return `bthwani.commission-policy.${archived ? 'archive.' : ''}v1.${scope}.`;
}

function valid(value: unknown): value is CommissionCheckpoint {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false;
  const c = value as Record<string, unknown>;
  return Object.keys(c).length === 4 && Number.isSafeInteger(c.storeId) && Number(c.storeId) > 0 &&
    Number.isSafeInteger(c.commissionBps) && Number(c.commissionBps) >= 0 && Number(c.commissionBps) <= 5000 &&
    Number.isSafeInteger(c.revision) && Number(c.revision) >= 0 &&
    typeof c.requestId === 'string' && uuidPattern.test(c.requestId) &&
    c.requestId !== '00000000-0000-0000-0000-000000000000';
}

function readCheckpoints(scope: string, archived: boolean): CommissionCheckpoint[] {
  const start = prefix(scope, archived);
  const result: CommissionCheckpoint[] = [];
  for (let i = 0; i < localStorage.length; i++) {
    const key = localStorage.key(i);
    if (!key?.startsWith(start)) continue;
    const value: unknown = JSON.parse(localStorage.getItem(key) ?? 'null');
    if (!valid(value) || key !== start + value.requestId) throw new Error('Invalid saved publication');
    result.push(value);
  }
  return result.sort((a, b) => a.requestId.localeCompare(b.requestId));
}

export const readCommissionCheckpoints = (scope: string) => readCheckpoints(scope, false);
export const readArchivedCommissionCheckpoints = (scope: string) => readCheckpoints(scope, true);

function sameCommand(a: CommissionCheckpoint, b: CommissionCheckpoint) {
  return a.storeId === b.storeId && a.commissionBps === b.commissionBps &&
    a.revision === b.revision && a.requestId === b.requestId;
}

function writeCheckpoint(scope: string, command: CommissionCheckpoint, archived: boolean) {
  if (!valid(command)) throw new Error('Invalid publication');
  const key = prefix(scope, archived) + command.requestId;
  const previous = localStorage.getItem(key);
  if (previous !== null) {
    const value: unknown = JSON.parse(previous);
    if (!valid(value) || !sameCommand(value, command)) throw new Error('Publication intent changed');
  }
  const raw = JSON.stringify(command);
  localStorage.setItem(key, raw);
  if (localStorage.getItem(key) !== raw) throw new Error('Publication checkpoint unavailable');
}

function removeCheckpoint(scope: string, command: CommissionCheckpoint, archived: boolean) {
  if (!valid(command)) throw new Error('Invalid publication');
  const key = prefix(scope, archived) + command.requestId, raw = localStorage.getItem(key);
  if (raw !== null) {
    const value: unknown = JSON.parse(raw);
    if (!valid(value) || !sameCommand(value, command)) throw new Error('Publication checkpoint changed');
  }
  localStorage.removeItem(key);
}

export function saveCommissionCheckpoint(scope: string, command: CommissionCheckpoint) {
  if (!valid(command)) throw new Error('Invalid publication');
  const saved = readCommissionCheckpoints(scope);
  const archived = readArchivedCommissionCheckpoints(scope);
  if (saved.some(c => c.storeId === command.storeId && !sameCommand(c, command)) ||
      [...saved, ...archived].some(c => c.requestId === command.requestId && !sameCommand(c, command)))
    throw new Error('Publication needs recovery');
  writeCheckpoint(scope, command, false);
}

export function removeCommissionCheckpoint(scope: string, command: CommissionCheckpoint) {
  removeCheckpoint(scope, command, false);
}

// Archiving preserves the exact intent without asserting whether it committed.
export function archiveCommissionCheckpoint(scope: string, command: CommissionCheckpoint) {
  if (!readCommissionCheckpoints(scope).some(c => sameCommand(c, command)))
    throw new Error('Publication checkpoint unavailable');
  writeCheckpoint(scope, command, true);
  removeCheckpoint(scope, command, false);
}

export function restoreCommissionCheckpoint(scope: string, command: CommissionCheckpoint) {
  if (!readArchivedCommissionCheckpoints(scope).some(c => sameCommand(c, command)))
    throw new Error('Archived publication unavailable');
  saveCommissionCheckpoint(scope, command);
  removeCheckpoint(scope, command, true);
}
