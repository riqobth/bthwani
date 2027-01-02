import * as SecureStore from 'expo-secure-store';
import { Platform } from 'react-native';
import { isNonNilUuid, type Session } from '@bthwani/api-client';

const web = Platform.OS === 'web';
const options = { keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY };
const environment = web
  ? ''
  : Array.from(
      JSON.stringify([process.env.EXPO_PUBLIC_API_URL, process.env.EXPO_PUBLIC_IDENTITY_URL]),
      (v) => (v.codePointAt(0) ?? 0).toString(16).padStart(6, '0'),
    ).join('');

export type PendingClassifiedCommand = {
  commandId: string;
  editingId: number | null;
  expectedRevision?: string;
  categoryId: number;
  cityId: number;
  title: string;
  description: string;
  priceMinor: number | null;
  currency: string;
  condition: 'new' | 'used' | 'other';
  contactPhone: string;
  allowPhone: boolean;
  allowSms: boolean;
  allowWhatsapp: boolean;
  submit: boolean;
};

function storageKey(session: Session): string {
  const mode = session.mode === 'native' ? 'native' : 'browser';
  return `bthwani.classified.pending.v1.${mode}.${environment}`;
}

function validPending(value: unknown): value is PendingClassifiedCommand {
  if (!value || typeof value !== 'object') return false;
  const cmd = value as Partial<PendingClassifiedCommand>;
  return (
    isNonNilUuid(cmd.commandId) &&
    (cmd.editingId === null || (typeof cmd.editingId === 'number' && Number.isSafeInteger(cmd.editingId) && cmd.editingId > 0)) &&
    typeof cmd.categoryId === 'number' &&
    typeof cmd.cityId === 'number' &&
    typeof cmd.title === 'string' &&
    typeof cmd.description === 'string' &&
    typeof cmd.currency === 'string' &&
    (cmd.condition === 'new' || cmd.condition === 'used' || cmd.condition === 'other') &&
    typeof cmd.contactPhone === 'string' &&
    typeof cmd.allowPhone === 'boolean' &&
    typeof cmd.allowSms === 'boolean' &&
    typeof cmd.allowWhatsapp === 'boolean' &&
    typeof cmd.submit === 'boolean'
  );
}

export function readPendingClassified(session?: Session): PendingClassifiedCommand | null {
  if (!session) return null;
  try {
    const key = storageKey(session);
    const raw = web ? globalThis.localStorage.getItem(key) : SecureStore.getItem(key, options);
    if (!raw) return null;
    const parsed: unknown = JSON.parse(raw);
    return validPending(parsed) ? parsed : null;
  } catch {
    return null;
  }
}

export function savePendingClassified(session: Session, command: PendingClassifiedCommand): void {
  try {
    const key = storageKey(session);
    const raw = JSON.stringify(command);
    if (web) globalThis.localStorage.setItem(key, raw);
    else SecureStore.setItem(key, raw, options);
  } catch {
    // Best effort persistence; caller still retains in-memory reference.
  }
}

export function clearPendingClassified(session?: Session): void {
  if (!session) return;
  try {
    const key = storageKey(session);
    if (web) globalThis.localStorage.removeItem(key);
    else SecureStore.setItem(key, '', options);
  } catch {
    // Ignore storage cleanup errors.
  }
}
