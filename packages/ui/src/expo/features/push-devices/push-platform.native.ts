import * as Notifications from 'expo-notifications';
import { Platform } from 'react-native';
import { localSimulation } from '../../development/local-simulation';

export const pushAvailable = Platform.OS === 'android' && !localSimulation;
export async function pushPermission() { return (await Notifications.getPermissionsAsync()).granted; }
async function token() {
  const result = await Notifications.getDevicePushTokenAsync();
  if (result.type !== 'android' || typeof result.data !== 'string') throw new Error('unsupported');
  return result.data;
}
export async function requestPushToken() {
  await Notifications.setNotificationChannelAsync('bthwani-foreground', {
    name: 'تحديثات بثواني', importance: Notifications.AndroidImportance.DEFAULT
  });
  if (!(await Notifications.requestPermissionsAsync()).granted) throw new Error('permission');
  return token();
}
export async function currentPushToken() {
  await Notifications.setNotificationChannelAsync('bthwani-foreground', {
    name: 'تحديثات بثواني', importance: Notifications.AndroidImportance.DEFAULT
  });
  if (!await pushPermission()) throw new Error('permission');
  return token();
}
export function listenPushToken(listener: (token: string) => void) {
  const subscription = Notifications.addPushTokenListener(result => {
    if (result.type === 'android' && typeof result.data === 'string') listener(result.data);
  });
  return () => subscription.remove();
}
