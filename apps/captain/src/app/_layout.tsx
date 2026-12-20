import {CaptainExperience} from '../features/delivery/CaptainExperience';
import {isEmbeddedAppearancePreview} from '@bthwani/experience';
import {useEffect} from 'react';
import {registerPwa} from '@bthwani/ui-expo/pwa';
import {PlatformDirection} from '@bthwani/ui-expo/direction';
import '../features/delivery/live-location';
import {useCalendars} from 'expo-localization';
import {ProductTimeProvider} from '@bthwani/ui-expo/date-time';
import { Stack } from 'expo-router';
import { Platform,View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { ThemeProvider, useDesignTheme } from '@bthwani/ui-expo/theme';



function AppRoutes(){
 const theme=useDesignTheme();
 return <SafeAreaView style={{flex:1,backgroundColor:theme.canvas}}>
  {Platform.OS==='web'&&isEmbeddedAppearancePreview()?<CaptainExperience/>:null}
  <View pointerEvents={Platform.OS==='web'&&isEmbeddedAppearancePreview()?'none':'auto'} style={Platform.OS==='web'&&isEmbeddedAppearancePreview()?{position:'absolute',width:0,height:0,overflow:'hidden'}:{flex:1}}>
  <Stack screenOptions={{headerShown:false,contentStyle:{backgroundColor:theme.canvas}}} />
  </View>
 </SafeAreaView>;
}

export default function Layout(){
 useEffect(()=>{if(Platform.OS!=='web'||!isEmbeddedAppearancePreview())registerPwa()},[]);
 const [calendar]=useCalendars();
 return <PlatformDirection><ProductTimeProvider uses24HourClock={calendar.uses24hourClock??undefined}><ThemeProvider app="captain" initialAppearance={Platform.OS==='web'?'system':'light'}><AppRoutes/></ThemeProvider></ProductTimeProvider></PlatformDirection>;
}
