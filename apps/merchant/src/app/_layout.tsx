import { Stack } from 'expo-router';
import { useColorScheme } from 'react-native';
import { TamaguiProvider } from 'tamagui';
import { config } from '../../tamagui.config';
export default function RootLayout(){
  const scheme=useColorScheme();
  return <TamaguiProvider config={config} defaultTheme={scheme==='dark'?'dark':'light'}>
    <Stack screenOptions={{headerShown:false}} />
  </TamaguiProvider>;
}
