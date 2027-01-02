import * as SecureStore from 'expo-secure-store';
import { Platform } from 'react-native';
import { isNonNilUuid, type CreateReservationInput, type Session } from '@bthwani/api-client';

const web = Platform.OS === 'web';
const options = { keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY };
const environment = web
  ? ''
  : Array.from(
      JSON.stringify([process.env.EXPO_PUBLIC_API_URL, process.env.EXPO_PUBLIC_IDENTITY_URL]),
      (v) => (v.codePointAt(0) ?? 0).toString(16).padStart(6, '0'),
    ).join('');

function storageKey(session: Session): string {
  const mode = session.mode === 'native' ? 'native' : 'browser';
  return `bthwani.reservation.pending.v1.${mode}.${environment}`;
}

function validCommand(value: unknown): value is CreateReservationInput {
  if (!value || typeof value !== 'object') return false;
  const cmd = value as Partial<CreateReservationInput>;
  return (
    isNonNilUuid(cmd.requestId) &&
    typeof cmd.offerId === 'number' &&
    Number.isSafeInteger(cmd.offerId) &&
    cmd.offerId > 0 &&
    typeof cmd.expectedOfferRevision === 'string' &&
    cmd.expectedOfferRevision.length > 0 &&
    (cmd.mode === 'date_range' || cmd.mode === 'appointment') &&
    typeof cmd.quantity === 'number' &&
    Number.isSafeInteger(cmd.quantity) &&
    cmd.quantity >= 1 &&
    typeof cmd.contactName === 'string' &&
    cmd.contactName.trim().length > 0 &&
    typeof cmd.phone === 'string' &&
    /^\+[1-9][0-9]{7,14}$/.test(cmd.phone) &&
    cmd.contactConsentVersion === 'reservation-contact-v1'
  );
}

export function readPendingReservation(session?: Session): CreateReservationInput | null {
  if (!session) return null;
  try {
    const key = storageKey(session);
    const raw = web ? globalThis.localStorage.getItem(key) : SecureStore.getItem(key, options);
    if (!raw) return null;
    const parsed: unknown = JSON.parse(raw);
    return validCommand(parsed) ? parsed : null;
  } catch {
    return null;
  }
}

export function savePendingReservation(session: Session, command: CreateReservationInput): void {
  try {
    const key = storageKey(session);
    const raw = JSON.stringify(command);
    if (web) globalThis.localStorage.setItem(key, raw);
    else SecureStore.setItem(key, raw, options);
  } catch {
    // Best effort persistence; in-memory ref still protects active tab retries.
  }
}

export function clearPendingReservation(session?: Session): void {
  if (!session) return;
  try {
    const key = storageKey(session);
    if (web) globalThis.localStorage.removeItem(key);
    else SecureStore.setItem(key, '', options);
  } catch {
    // Ignore storage cleanup errors.
  }
}
