import {useCalendars} from 'expo-localization';
import {ProductTimeProvider} from '@bthwani/ui-expo/date-time';
import { Stack } from 'expo-router';
import { SafeAreaView } from 'react-native-safe-area-context';
import { ThemeProvider, useDesignTheme } from '@bthwani/ui-expo/theme';
import Customer from '../features/home/CustomerHome';

function AppRoutes() {
  const theme = useDesignTheme();
  return (
    <SafeAreaView style={{ flex: 1, backgroundColor: theme.canvas }}>
      <Customer />
      <Stack screenOptions={{ headerShown: false, contentStyle: { backgroundColor: theme.canvas } }} />
    </SafeAreaView>
  );
}

export default function Layout() {
  const [calendar]=useCalendars();
  return <ProductTimeProvider uses24HourClock={calendar.uses24hourClock??undefined}><ThemeProvider><AppRoutes /></ThemeProvider></ProductTimeProvider>;
}
