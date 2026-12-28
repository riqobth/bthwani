// Bundlers require static asset paths. Font identity and weight names belong to the design system.
export const nativeFontAssets={
 readex:{
  '400':require('./fonts/ReadexPro_400Regular.ttf'),
  '600':require('./fonts/ReadexPro_600SemiBold.ttf'),
  '700':require('./fonts/ReadexPro_700Bold.ttf'),
 },
 'ibm-plex':{
  '400':require('./fonts/IBMPlexSansArabic_400Regular.ttf'),
  '600':require('./fonts/IBMPlexSansArabic_600SemiBold.ttf'),
  '700':require('./fonts/IBMPlexSansArabic_700Bold.ttf'),
 },
 cairo:{
  '400':require('./fonts/Cairo_400Regular.ttf'),
  '600':require('./fonts/Cairo_600SemiBold.ttf'),
  '700':require('./fonts/Cairo_700Bold.ttf'),
 },
} as const;
