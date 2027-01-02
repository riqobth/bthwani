import {AccountRecovery,isAccountRecoveryPage} from '@bthwani/ui/account-recovery';
import {isEmbeddedAppearancePreview} from '@bthwani/ui/shared/appearance-preview';
import {useEffect} from 'react';
import {registerPwa} from '@bthwani/ui/pwa';
import {PlatformDirection} from '@bthwani/ui/direction';
import {useCalendars} from 'expo-localization';
import {ProductTimeProvider} from '@bthwani/ui/date-time';
import { Stack, useGlobalSearchParams } from 'expo-router';
import { Platform, StatusBar, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { ThemeProvider, useDesignAppearance, useDesignTheme } from '@bthwani/ui/theme';
import {CustomerDeviceActionProvider} from '@bthwani/ui/device-action';
import {DeviceAppearancePreferences} from '@bthwani/ui/device-appearance';
import Customer from '../features/home/CustomerHome';
import {isPublicPassengerRideTrackingPage,PublicPassengerRideTrackingPage} from '../features/mobility/PublicPassengerRideTracking';
import {isPublicDeliveryTrackingPage,PublicDeliveryTrackingPage} from '../features/orders/PublicDeliveryTracking';
import {CustomerExperience} from '../features/stores/CustomerExperience';



function AppRoutes() {
  const theme = useDesignTheme();
  const { scheme } = useDesignAppearance();
  const { rides } = useGlobalSearchParams<{ rides?: string }>();
  const rideTracking=isPublicPassengerRideTrackingPage();
  const tracking=isPublicDeliveryTrackingPage();
  const recovery=isAccountRecoveryPage();
  const preview=!recovery&&Platform.OS==='web'&&isEmbeddedAppearancePreview();
  const rideMapFullscreen=rides==='1'&&!rideTracking&&!tracking&&!recovery&&!preview;
  return (
    <SafeAreaView edges={rideMapFullscreen?['left','right','bottom']:undefined} role={Platform.OS==='web'?'main':undefined} style={{ flex: 1, backgroundColor: theme.canvas }}>
      <StatusBar barStyle={scheme==='dark'?'light-content':'dark-content'} />
      {rideTracking?<PublicPassengerRideTrackingPage/>:tracking?<PublicDeliveryTrackingPage/>:preview?<CustomerExperience/>:<DeviceAppearancePreferences storageKey="bthwani.customer.color-scheme.v1">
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
  return <PlatformDirection><ProductTimeProvider uses24HourClock={calendar.uses24hourClock??undefined}><ThemeProvider app="customer" initialAppearance={Platform.OS==='web'?'system':'light'}><CustomerDeviceActionProvider><AppRoutes /></CustomerDeviceActionProvider></ThemeProvider></ProductTimeProvider></PlatformDirection>;
}
