import { Stack } from 'expo-router';
import { SafeAreaView } from 'react-native-safe-area-context';
import { ThemeProvider, useDesignTheme } from '@bthwani/ui-expo/theme';

function AppRoutes(){
 const theme=useDesignTheme();
 return <SafeAreaView style={{flex:1,backgroundColor:theme.canvas}}>
  <Stack screenOptions={{headerShown:false,contentStyle:{backgroundColor:theme.canvas}}} />
 </SafeAreaView>;
}

export default function Layout(){
 return <ThemeProvider><AppRoutes/></ThemeProvider>;
}
