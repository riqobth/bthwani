// Canonical product color values, independent of the rendering library.
// Preserve existing light-surface values; theme expansion requires visual verification.
const primary = '#12634F';
const white = '#ffffff';
const tint = '#D8EEE5';

export const colors = {
 actionPrimary: primary,
 textAccent: primary,
 surfaceCanvas: '#F3F6F4',
 surfaceOperator: '#f4f7f5',
 surfaceRaised: white,
 surfaceTint: tint,
 borderSubtle: '#e5ece8',
 brandDeep: '#113D36',
 brandHighlight: '#96E7BD',
 textOnAction: white,
 textOnBrand: white,
 textOnBrandMuted: tint,
 warningText: '#713F12',
} as const;

// Product-owned renderer-independent theme and spacing roles.
export const spacing = {1:4,2:8,3:12,4:16,5:20,6:24} as const;
export const radii = {3:10,4:14,5:18} as const;
export const typography = {body:16,item:18,section:21,title:26} as const;
const sharedRoles={
 action:colors.actionPrimary,actionPressed:colors.brandDeep,onAction:colors.textOnAction,
 brand:colors.brandDeep,brandHighlight:colors.brandHighlight,
 onBrand:colors.textOnBrand,onBrandMuted:colors.textOnBrandMuted,
 focusOnAction:colors.textOnAction,
} as const;
export const controlMetrics={minHeight:48,minWidth:48,radius:12,borderWidth:2,paddingHorizontal:14,paddingVertical:10} as const;
export const themes = {
 light:{...sharedRoles,canvas:colors.surfaceCanvas,surface:colors.surfaceRaised,tint:colors.surfaceTint,
  text:colors.brandDeep,muted:'#52635C',border:colors.borderSubtle,controlBorder:'#71867A',accent:colors.textAccent,control:'#E8EFEA',
  disabled:'#DCE3DF',disabledText:'#52635C',focus:colors.actionPrimary,warning:colors.warningText},
 dark:{...sharedRoles,canvas:'#14241F',surface:'#20362E',tint:'#314D3E',
  text:'#F3F7F3',muted:'#BDCEC5',border:'#557064',controlBorder:'#90A69A',accent:colors.brandHighlight,control:'#314D3E',
  disabled:'#3B5047',disabledText:'#D0DDD5',focus:colors.brandHighlight,warning:'#FFD59A'},
} as const;

export type ThemeColorRole=keyof typeof themes.light;
