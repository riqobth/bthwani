import {AccountRecovery,isAccountRecoveryPage} from '@bthwani/ui-expo/account-recovery';
import {isEmbeddedAppearancePreview} from '@bthwani/experience';
import {useEffect} from 'react';
import {registerPwa} from '@bthwani/ui-expo/pwa';
import {PlatformDirection} from '@bthwani/ui-expo/direction';
import {useCalendars} from 'expo-localization';
import {ProductTimeProvider} from '@bthwani/ui-expo/date-time';
import { Stack } from 'expo-router';
import { Platform, StatusBar, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { ThemeProvider, useDesignAppearance, useDesignTheme } from '@bthwani/ui-expo/theme';
import {DeviceAppearancePreferences} from '@bthwani/ui-expo/device-appearance';
import Customer from '../features/home/CustomerHome';
import {CustomerExperience} from '../features/stores/CustomerExperience';



function AppRoutes() {
  const theme = useDesignTheme();
  const { scheme } = useDesignAppearance();
  const recovery=isAccountRecoveryPage();
  const preview=!recovery&&Platform.OS==='web'&&isEmbeddedAppearancePreview();
  return (
    <SafeAreaView style={{ flex: 1, backgroundColor: theme.canvas }}>
      <StatusBar barStyle={scheme==='dark'?'light-content':'dark-content'} />
      {preview?<CustomerExperience/>:<DeviceAppearancePreferences storageKey="bthwani.customer.color-scheme.v1">
        {recovery?<AccountRecovery/>:<Customer/>}
      </DeviceAppearancePreferences>}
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
  useEffect(() => { if(Platform.OS!=='web'||!isEmbeddedAppearancePreview())registerPwa(); }, []);
  const [calendar]=useCalendars();
  return <PlatformDirection><ProductTimeProvider uses24HourClock={calendar.uses24hourClock??undefined}><ThemeProvider app="customer" initialAppearance={Platform.OS==='web'?'system':'light'}><AppRoutes /></ThemeProvider></ProductTimeProvider></PlatformDirection>;
}
