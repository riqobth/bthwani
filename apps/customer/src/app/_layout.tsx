import { SafeAreaView } from 'react-native-safe-area-context';
import { Stack } from 'expo-router';
import { TamaguiProvider } from 'tamagui';
import { config } from '../../../../packages/ui-expo/src/config';

export default function Layout(){
 return <TamaguiProvider config={config} defaultTheme="light">
  <SafeAreaView style={{flex:1,backgroundColor:'#F3F6F4'}}>
   <Stack screenOptions={{headerShown:false}} />
  </SafeAreaView>
 </TamaguiProvider>;
}
