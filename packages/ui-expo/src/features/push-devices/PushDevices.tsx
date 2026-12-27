import { useEffect, useState, useSyncExternalStore } from 'react';
import { uuid } from 'expo';
import * as SecureStore from 'expo-secure-store';
import { AppState } from 'react-native';
import { ServiceError, type PushRole, type Session } from '@bthwani/api-client';
import { Body, Button, Stack } from '../../components';
import type { Client } from '../delivery-board';
import { currentPushToken, listenPushToken, pushAvailable, pushPermission, requestPushToken } from './push-platform';

const enabled: Record<PushRole, boolean> = { customer: false, merchant: false, captain: false };
const registered: Record<PushRole, boolean> = { customer: false, merchant: false, captain: false };
const listeners = new Set<() => void>();
const subscribe = (listener: () => void) => { listeners.add(listener); return () => { listeners.delete(listener); }; };
function update(role: PushRole, on: boolean, active = registered[role]) {
  enabled[role] = on; registered[role] = active;
  for (const listener of listeners) listener();
}
export function usePushRegistered(role: PushRole) {
  return useSyncExternalStore(subscribe, () => registered[role], () => false);
}
const pref = (role: PushRole) => `bthwani.push.${role}`;
const pushDescription: Record<PushRole, string> = {
  customer: 'إشعارات Android في الخلفية لرسائل الطلبات. يطبق الجهاز قيوده على التسليم. تتطلب إعداد خادم FCM. إعداد هذا الجهاز مستقل عن الحساب.',
  merchant: 'إشعارات Android في الخلفية لرسائل الطلبات. يطبق الجهاز قيوده على التسليم. تتطلب إعداد خادم FCM. إعداد هذا الجهاز مستقل عن الحساب.',
  captain: 'إشعارات Android في الخلفية لعروض الكابتن. يطبق الجهاز قيوده على التسليم. تتطلب إعداد خادم FCM. إعداد هذا الجهاز مستقل عن الحساب.',
};
const idKey = (role: PushRole) => `bthwani.push-installation.${role}`;
const initialization = new Map<PushRole, Promise<void>>();
const ids = new Map<PushRole, Promise<string>>();
const queues: Partial<Record<PushRole, Promise<unknown>>> = {};
const suspended: Partial<Record<PushRole, boolean>> = {};
function serial<T>(role: PushRole, task: () => Promise<T>): Promise<T> {
  const next = (queues[role] ?? Promise.resolve()).catch(() => {}).then(task);
  queues[role] = next;
  return next;
}
function initialize(role: PushRole) {
  let work = initialization.get(role);
  if (!work) {
    work = SecureStore.getItemAsync(pref(role)).then(value => update(role, value === 'on', false))
      .catch(() => update(role, false, false));
    initialization.set(role, work);
  }
  return work;
}
function installation(role: PushRole) {
  let work = ids.get(role);
  if (!work) {
    work = (async () => {
      const existing = await SecureStore.getItemAsync(idKey(role));
      if (existing) return existing;
      const id = uuid.v4();
      await SecureStore.setItemAsync(idKey(role), id);
      return id;
    })().catch(error => { ids.delete(role); throw error; });
    ids.set(role, work);
  }
  return work;
}

async function rotateInstallation(role: PushRole) {
  const id = uuid.v4();
  await SecureStore.setItemAsync(idKey(role), id);
  ids.set(role, Promise.resolve(id));
  return id;
}

// Called before logout. A failed unlink never prevents ending the identity session.
export async function unlinkPushDevice(client: Client, session: Session, role: PushRole) {
  if (!pushAvailable || session.mode !== 'native') return;
  suspended[role] = true;
  update(role, enabled[role], false);
  try {
    await serial(role, async () => {
      const id = await SecureStore.getItemAsync(idKey(role));
      if (id) await client.removePushDevice(session, id);
    });
  } catch { /* An unlinked device expires after 30 days without refresh. */ }
}

export function PushDeviceSettings({ appRole:role, client, session }: { appRole: PushRole; client: Client; session: Session }) {
  const on = useSyncExternalStore(subscribe, () => enabled[role], () => false);
  const active = usePushRegistered(role);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  useEffect(() => { if (pushAvailable) void initialize(role); }, [role]);
  if (!pushAvailable || session.mode !== 'native') return null;
  async function toggle() {
    if (busy) return;
    setBusy(true); setMessage('');
    try {
      await initialize(role);
      if (enabled[role]) {
        suspended[role] = true;
        await serial(role, async () => {
          const id = await SecureStore.getItemAsync(idKey(role));
          if (id) await client.removePushDevice(session, id);
        });
        await SecureStore.setItemAsync(pref(role), 'off');
        update(role, false, false);
      } else {
        await requestPushToken(); // Permission is requested only on this explicit action.
        await SecureStore.setItemAsync(pref(role), 'on');
        suspended[role] = false;
        update(role, true, false);
      }
    } catch { suspended[role] = false; setMessage('تعذّر تفعيل أو إيقاف تسجيل الجهاز. تحقق من الإذن والاتصال وأعد المحاولة.'); }
    finally { setBusy(false); }
  }
  return <Stack gap="sm">
    <Body>{pushDescription[role]}</Body>
    <Body color="muted">{on ? active ? 'الجهاز مسجّل' : 'بانتظار تسجيل الجهاز' : 'غير مفعّلة'}</Body>
    <Button disabled={busy} onPress={() => void toggle()}>{on ? 'إيقاف إشعارات الخلفية' : 'تفعيل إشعارات الخلفية'}</Button>
    {message ? <Body role="status">{message}</Body> : null}
  </Stack>;
}

export function PushDeviceRegistration({ appRole:role, client, session }: { appRole: PushRole; client: Client; session: Session }) {
  const on = useSyncExternalStore(subscribe, () => enabled[role], () => false);
  useEffect(() => { if (pushAvailable && session.mode === 'native') void initialize(role); }, [role, session]);
  useEffect(() => {
    if (!pushAvailable || !on || session.mode !== 'native') return;
    let live = true;
    let generation = 0;
    let timer: ReturnType<typeof setTimeout> | undefined;
    suspended[role] = false;
    async function register(current: number, supplied?: string) {
      if (!live || current !== generation || suspended[role]) return;
      try {
        const token = supplied ?? await currentPushToken();
        const id = await installation(role);
        await serial(role, async () => {
          if (!live || current !== generation || suspended[role]) return;
          try { await client.registerPushDevice(session, id, role, token); }
          catch (error) {
            if (!(error instanceof ServiceError) || error.status !== 409 || !live || suspended[role]) throw error;
            const replacement = await rotateInstallation(role);
            await client.registerPushDevice(session, replacement, role, token);
          }
          if (live && current === generation) update(role, true, true);
        });
      } catch {
        if (live && current === generation) {
          update(role, true, false);
          timer = setTimeout(() => void register(current), 60000);
        }
      }
    }
    const stopListening = listenPushToken(token => {
      generation++;
      if (timer !== undefined) clearTimeout(timer);
      void register(generation, token);
    });
    const app = AppState.addEventListener('change', state => {
      generation++;
      if (timer !== undefined) clearTimeout(timer);
      if (state === 'active') void register(generation);
      else update(role, true, false);
    });
    void register(generation);
    return () => {
      live = false; generation++;
      if (timer !== undefined) clearTimeout(timer);
      stopListening(); app.remove();
      update(role, enabled[role], false);
    };
  }, [on, role, client, session]);
  return null;
}
