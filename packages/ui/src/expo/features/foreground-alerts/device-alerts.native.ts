import * as Notifications from 'expo-notifications';
import { Platform } from 'react-native';

export const available = true;
const channel = 'bthwani-foreground';
Notifications.setNotificationHandler({
  // Foreground updates are handled by the opt-in local inbox monitor.
  // Background FCM notifications are presented by Android.
  handleNotification: async notification => {
    const show = notification.request.trigger?.type !== 'push';
    return { shouldShowBanner: show, shouldShowList: show, shouldPlaySound: false, shouldSetBadge: false };
  }
});
export async function permissionGranted() {
  return (await Notifications.getPermissionsAsync()).granted;
}
export async function requestPermission() {
  if (Platform.OS === 'android') {
    await Notifications.setNotificationChannelAsync(channel, {
      name: 'تحديثات بثواني', importance: Notifications.AndroidImportance.DEFAULT
    });
  }
  return (await Notifications.requestPermissionsAsync()).granted;
}
export async function showAlert() {
  await Notifications.scheduleNotificationAsync({
    content: { title: 'بثواني', body: 'لديك تحديث جديد. افتح التطبيق للاطلاع عليه.' },
    trigger: Platform.OS === 'android' ? { channelId: channel } : null
  });
}
