import {AccountRecovery,isAccountRecoveryPage} from '@bthwani/ui-expo/account-recovery';
import {DeviceAppearancePreferences} from '@bthwani/ui-expo/device-appearance';
import {CaptainExperience} from '../features/delivery/CaptainExperience';
import {isEmbeddedAppearancePreview} from '@bthwani/experience';
import {useEffect} from 'react';
import {registerPwa} from '@bthwani/ui-expo/pwa';
import {PlatformDirection} from '@bthwani/ui-expo/direction';
import '../features/delivery/live-location';
import {useCalendars} from 'expo-localization';
import {ProductTimeProvider} from '@bthwani/ui-expo/date-time';
import { Stack } from 'expo-router';
import { Platform, StatusBar } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { ThemeProvider, useDesignAppearance, useDesignTheme } from '@bthwani/ui-expo/theme';



function AppRoutes(){
 const theme=useDesignTheme();
 const {scheme}=useDesignAppearance();
 const preview=Platform.OS==='web'&&isEmbeddedAppearancePreview();
 return <SafeAreaView style={{flex:1,backgroundColor:theme.canvas}}>
  <StatusBar barStyle={scheme==='dark'?'light-content':'dark-content'}/>
  {isAccountRecoveryPage()?<AccountRecovery/>:preview?<CaptainExperience/>:<DeviceAppearancePreferences storageKey="bthwani.captain.color-scheme.v1">
   <Stack screenOptions={{headerShown:false,contentStyle:{backgroundColor:theme.canvas}}} />
  </DeviceAppearancePreferences>}
 </SafeAreaView>;
}

export default function Layout(){
 useEffect(()=>{if(Platform.OS!=='web'||!isEmbeddedAppearancePreview())registerPwa()},[]);
 const [calendar]=useCalendars();
 return <PlatformDirection><ProductTimeProvider uses24HourClock={calendar.uses24hourClock??undefined}><ThemeProvider app="captain" initialAppearance={Platform.OS==='web'?'system':'light'}><AppRoutes/></ThemeProvider></ProductTimeProvider></PlatformDirection>;
}
