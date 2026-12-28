import { Platform } from 'react-native';
import * as SecureStore from 'expo-secure-store';
import { isNonNilUuid, type SubmitVehicleInspectionInput } from '@bthwani/api-client';

const key = (captainId: number) => `bthwani.captain-inspection.${captainId}.v1`;
const options = { keychainAccessible: SecureStore.WHEN_UNLOCKED_THIS_DEVICE_ONLY };
export class InvalidInspectionDraft extends Error {}

export async function readInspectionDraft(captainId: number): Promise<SubmitVehicleInspectionInput | null> {
  const raw = Platform.OS === 'web'
    ? window.sessionStorage.getItem(key(captainId))
    : await SecureStore.getItemAsync(key(captainId), options);
  if (raw === null) return null;
  let value: Partial<SubmitVehicleInspectionInput>;
  try {
    value = JSON.parse(raw) as Partial<SubmitVehicleInspectionInput>;
  } catch {
    throw new InvalidInspectionDraft();
  }
  if (!value || typeof value !== 'object' || !isNonNilUuid(value.requestId) ||
      !Number.isSafeInteger(value.vehicleId) || (value.vehicleId ?? 0) < 1 ||
      !Number.isSafeInteger(value.vehicleRevision) ||
      (value.vehicleRevision ?? 0) < 1 || (value.findings !== 'none' && value.findings !== 'reported') ||
      typeof value.notes !== 'string' || Array.from(value.notes).length > 500) throw new InvalidInspectionDraft();
  return value as SubmitVehicleInspectionInput;
}

export async function saveInspectionDraft(captainId: number, value: SubmitVehicleInspectionInput | null) {
  if (Platform.OS === 'web') {
    if (value) window.sessionStorage.setItem(key(captainId), JSON.stringify(value));
    else window.sessionStorage.removeItem(key(captainId));
  } else if (value) {
    await SecureStore.setItemAsync(key(captainId), JSON.stringify(value), options);
  } else {
    await SecureStore.deleteItemAsync(key(captainId), options);
  }
}
