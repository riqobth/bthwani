import {AccountRecovery,isAccountRecoveryPage} from '@bthwani/ui-expo/account-recovery';
import {CaptainExperience} from '../features/delivery/CaptainExperience';
import {isEmbeddedAppearancePreview} from '@bthwani/experience';
import {useEffect} from 'react';
import {registerPwa} from '@bthwani/ui-expo/pwa';
import {PlatformDirection} from '@bthwani/ui-expo/direction';
import '../features/delivery/live-location';
import {useCalendars} from 'expo-localization';
import {ProductTimeProvider} from '@bthwani/ui-expo/date-time';
import { Stack } from 'expo-router';
import { Platform } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { ThemeProvider, useDesignTheme } from '@bthwani/ui-expo/theme';



function AppRoutes(){
 const theme=useDesignTheme();
 const preview=Platform.OS==='web'&&isEmbeddedAppearancePreview();
 return <SafeAreaView style={{flex:1,backgroundColor:theme.canvas}}>
  {isAccountRecoveryPage()?<AccountRecovery/>:preview?<CaptainExperience/>:<Stack screenOptions={{headerShown:false,contentStyle:{backgroundColor:theme.canvas}}} />}
 </SafeAreaView>;
}

export default function Layout(){
 useEffect(()=>{if(Platform.OS!=='web'||!isEmbeddedAppearancePreview())registerPwa()},[]);
 const [calendar]=useCalendars();
 return <PlatformDirection><ProductTimeProvider uses24HourClock={calendar.uses24hourClock??undefined}><ThemeProvider app="captain" initialAppearance={Platform.OS==='web'?'system':'light'}><AppRoutes/></ThemeProvider></ProductTimeProvider></PlatformDirection>;
}
