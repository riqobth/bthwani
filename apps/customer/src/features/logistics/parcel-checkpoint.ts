import * as SecureStore from 'expo-secure-store';
import { Platform } from 'react-native';
import { isNonNilUuid } from '@bthwani/api-client';

const web = Platform.OS === 'web';
const deviceOnly = { keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY };
const environment = web ? '' : Array.from(JSON.stringify([
  process.env.EXPO_PUBLIC_API_URL, process.env.EXPO_PUBLIC_IDENTITY_URL,
]), value => value.codePointAt(0)!.toString(16).padStart(6, '0')).join('');

function prefix(scope: string) {
  if (!/^[a-f0-9]{64}$/.test(scope)) throw new Error('Unverified parcel checkpoint owner');
  return `bthwani.parcel.v1.${scope}.${environment}`;
}

export function readParcelCheckpoint(scope: string): string | undefined {
  const key = prefix(scope);
  if (!web) {
    const value = SecureStore.getItem(key, deviceOnly);
    if (!value) return undefined;
    if (!isNonNilUuid(value)) throw new Error('Invalid parcel checkpoint');
    return value;
  }
  const store = globalThis.localStorage;
  // Store each opaque ID independently so simultaneous browser tabs cannot replace one another's checkpoint.
  for (let i = 0; i < store.length; i++) {
    const item = store.key(i);
    if (!item?.startsWith(key)) continue;
    const value = item.slice(key.length);
    if (!isNonNilUuid(value)) throw new Error('Invalid parcel checkpoint');
    return value;
  }
  return undefined;
}

export function saveParcelCheckpoint(scope: string, id: string): void {
  const key = prefix(scope);
  if (!isNonNilUuid(id)) throw new Error('Invalid parcel checkpoint');
  if (web) globalThis.localStorage.setItem(key + id, '1');
  else {
    const existing = readParcelCheckpoint(scope);
    if (existing && existing !== id) throw new Error('Parcel checkpoint is already occupied');
    SecureStore.setItem(key, id, deviceOnly);
  }
}

export function clearParcelCheckpoint(scope: string, id: string): void {
  const key = prefix(scope);
  if (!isNonNilUuid(id)) throw new Error('Invalid parcel checkpoint');
  if (web) globalThis.localStorage.removeItem(key + id);
  // Keep synchronous behavior, as in the established cart checkpoint.
  else if (SecureStore.getItem(key, deviceOnly) === id) SecureStore.setItem(key, '', deviceOnly);
}
