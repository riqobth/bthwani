import { useEffect, useState, useSyncExternalStore } from 'react';
import * as SecureStore from 'expo-secure-store';
import { AppState } from 'react-native';
import type { Session } from '@bthwani/api-client';
import { Body, Button, Stack } from '../../components';
import type { Client } from '../delivery-board';
import { observeAlerts } from './alert-state';
import { available, permissionGranted, requestPermission, showAlert } from './device-alerts';

type Role = 'customer' | 'merchant' | 'captain';
const enabled: Record<Role, boolean> = { customer: false, merchant: false, captain: false };
const listeners = new Set<() => void>();
const subscribe = (listener: () => void) => { listeners.add(listener); return () => { listeners.delete(listener); }; };
function update(role: Role, value: boolean) {
  enabled[role] = value;
  for (const listener of listeners) listener();
}
const storageKey = (role: Role) => `bthwani.foreground-alerts.${role}`;

// The preference belongs to this app on this device, and contains no account data.
const initialized = new Map<Role, Promise<void>>();
function initialize(role: Role) {
  let work = initialized.get(role);
  if (!work) {
    work = (async () => {
      try {
        const saved = await SecureStore.getItemAsync(storageKey(role));
        update(role, saved === 'on' && await permissionGranted());
      } catch { update(role, false); }
    })();
    initialized.set(role, work);
  }
  return work;
}

export function ForegroundAlertSettings({ appRole:role }: { appRole: Role }) {
  const on = useSyncExternalStore(subscribe, () => enabled[role], () => false);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  useEffect(() => { if (available) void initialize(role); }, [role]);
  if (!available) return null;
  async function toggle() {
    if (busy) return;
    setBusy(true); setMessage('');
    try {
      await initialize(role);
      if (enabled[role]) {
        update(role, false);
        await SecureStore.setItemAsync(storageKey(role), 'off');
      } else {
        if (!await requestPermission()) { setMessage('لم يُسمح بالإشعارات. يمكنك تعديل الإذن من إعدادات الجهاز.'); return; }
        await SecureStore.setItemAsync(storageKey(role), 'on');
        update(role, true);
      }
    } catch { setMessage('تعذّر حفظ إعداد التنبيهات.'); }
    finally { setBusy(false); }
  }
  return <Stack gap="sm">
    <Body align="right">إعداد هذا الجهاز لتنبيهات التطبيق عند فتحه فقط. لا تصل هذه التنبيهات عند إغلاقه.</Body>
    <Button disabled={busy} onPress={() => void toggle()}>{on ? 'إيقاف التنبيهات أثناء الفتح' : 'تفعيل التنبيهات أثناء الفتح'}</Button>
    {message ? <Body role="status" align="right">{message}</Body> : null}
  </Stack>;
}

export function ForegroundAlertMonitor({ appRole:role, client, session, storeId }: {
  appRole: Role; client: Client; session: Session; storeId?: number;
}) {
  const on = useSyncExternalStore(subscribe, () => enabled[role], () => false);
  useEffect(() => { if (available) void initialize(role); }, [role]);
  useEffect(() => {
    if (!available || !on || (role === 'merchant' && storeId === undefined)) return;
    let live = true;
    let generation = 0;
    let permissionChecked = false;
    let timer: ReturnType<typeof setTimeout> | undefined;
    const seen = new Map<string, ReadonlySet<string>>();
    async function poll(current: number) {
      if (!live || current !== generation) return;
      if (!permissionChecked) {
        try {
          const granted = await permissionGranted();
          if (!live || current !== generation) return;
          if (!granted) { update(role, false); return; }
          permissionChecked = true;
        } catch {
          if (live && current === generation) timer = setTimeout(() => void poll(current), 12000);
          return;
        }
      }
      const sources: [string, () => Promise<string[]>][] = role === 'captain' ? [
        ['offers', async () => (await client.captainTasks(session)).filter(t => t.stage === 'offered' && (t.offerSeconds ?? 0) > 0)
          .map(t => `${t.orderId}:${t.revision}`)]
      ] : [
        ['messages', async () => (await client.messageNotifications(session, role === 'merchant' ? storeId : undefined))
          .items.map(n => String(n.latestId))],
        ...(role === 'customer' ? [['support', async () => (await client.supportNotifications(session)).items.map(n => String(n.id))] as [string, () => Promise<string[]>]] : [])
      ];
      let fresh = false;
      await Promise.all(sources.map(async ([name, load]) => {
        try {
          const keys = await load();
          if (!live || current !== generation) return;
          const result = observeAlerts(seen.get(name), keys);
          seen.set(name, result.seen);
          if (result.fresh.length) fresh = true;
        } catch { /* Keep the previous snapshot when the service is unavailable. */ }
      }));
      if (!live || current !== generation) return;
      if (fresh && (AppState.currentState === 'active' || AppState.currentState == null)) {
        try {
          if (!await permissionGranted()) { update(role, false); return; }
          if (live && current === generation) await showAlert();
        }
        catch { /* The inbox remains available if device delivery fails. */ }
      }
      if (live && current === generation) timer = setTimeout(() => void poll(current), 12000);
    }
    const sub = AppState.addEventListener('change', state => {
      generation++;
      permissionChecked = false;
      if (timer !== undefined) clearTimeout(timer);
      if (state === 'active') void poll(generation);
      else seen.clear();
    });
    void poll(generation);
    return () => { live = false; generation++; if (timer !== undefined) clearTimeout(timer); sub.remove(); };
  }, [on, role, client, session, storeId]);
  return null;
}
