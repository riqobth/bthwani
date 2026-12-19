import {useEffect} from 'react';
import {registerCustomerPwa} from '../pwa';
import {PlatformDirection} from '@bthwani/ui-expo/direction';
import {useCalendars} from 'expo-localization';
import {ProductTimeProvider} from '@bthwani/ui-expo/date-time';
import { Stack } from 'expo-router';
import { Platform, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { ThemeProvider, useDesignTheme } from '@bthwani/ui-expo/theme';
import Customer from '../features/home/CustomerHome';

function AppRoutes() {
  const theme = useDesignTheme();
  return (
    <SafeAreaView style={{ flex: 1, backgroundColor: theme.canvas }}>
      <Customer />
      {/* The workspace owns the visible screen across Store routes. Keep the
          router mounted without taking space from the workspace. */}
      <View pointerEvents="none" accessibilityElementsHidden importantForAccessibility="no-hide-descendants"
        style={{ position: 'absolute', width: 0, height: 0, overflow: 'hidden' }}>
        <Stack screenOptions={{ headerShown: false, contentStyle: { backgroundColor: theme.canvas } }} />
      </View>
    </SafeAreaView>
  );
}

export default function Layout() {
  useEffect(() => { registerCustomerPwa(); }, []);
  const [calendar]=useCalendars();
  return <PlatformDirection><ProductTimeProvider uses24HourClock={calendar.uses24hourClock??undefined}><ThemeProvider app="customer" initialAppearance={Platform.OS==='web'?'system':'light'}><AppRoutes /></ThemeProvider></ProductTimeProvider></PlatformDirection>;
}
