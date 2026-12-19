export const appearanceFonts=['readex','ibm-plex','cairo'] as const;
export type AppearanceFont=typeof appearanceFonts[number];
export function validAppearanceFont(value:unknown):value is AppearanceFont{
 return typeof value==='string'&&(appearanceFonts as readonly string[]).includes(value);
}
export const fontFamilies={
 readex:{label:'Readex Pro',family:'Readex Pro',faces:{'400':'ReadexPro_400Regular','600':'ReadexPro_600SemiBold','700':'ReadexPro_700Bold'}},
 'ibm-plex':{label:'IBM Plex Sans Arabic',family:'IBM Plex Sans Arabic',faces:{'400':'IBMPlexArabic_400','600':'IBMPlexArabic_600','700':'IBMPlexArabic_700'}},
 cairo:{label:'Cairo',family:'Cairo',faces:{'400':'Cairo_400','600':'Cairo_600','700':'Cairo_700'}},
} as const;

export const fontFallback='system-ui, sans-serif';
