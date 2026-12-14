import { colors } from '@bthwani/design-tokens';
import { SafeAreaView } from 'react-native-safe-area-context';
import { Stack } from 'expo-router';
import { TamaguiProvider } from 'tamagui';
import { config } from '@bthwani/ui-expo/theme';

export default function Layout(){
 return <TamaguiProvider config={config} defaultTheme="light">
  <SafeAreaView style={{flex:1,backgroundColor:colors.surfaceCanvas}}>
   <Stack screenOptions={{headerShown:false}} />
  </SafeAreaView>
 </TamaguiProvider>;
}
