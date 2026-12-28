// Canonical BTHWANI semantic colors. Published appearance overrides are resolved
// in application-appearance.ts; status roles remain independent of brand.
const brand = {
  brand: '#123B4A',
  brandActive: '#21677B',
  brandHighlight: '#F26A3D',
  onBrand: '#FFFFFF',
  onBrandMuted: '#D9ECEB',
} as const;

const light = {
  ...brand,
  highlight: '#A8DFDC',
  onHighlight: '#173441',
  canvas: '#FBFCFA',
  surface: '#FFFFFF',
  elevated: '#FFFFFF',
  tint: '#EAF5F3',
  text: '#173441',
  muted: '#52646D',
  accent: '#21677B',
  action: '#B83D1B',
  actionPressed: '#963016',
  onAction: '#FFFFFF',
  control: '#EAF5F3',
  border: '#D5E3E2',
  controlBorder: '#70868D',
  focus: '#21677B',
  focusOnAction: '#FFFFFF',
  disabled: '#E5ECEB',
  disabledText: '#52646D',
  success: '#126B34',
  successSurface: '#E8F6EC',
  warning: '#8F5200',
  warningSurface: '#FFF4E0',
  danger: '#9B1222',
  dangerSurface: '#FDF0F1',
  info: '#174CA8',
  infoSurface: '#EAF1FD',
  overlay: 'rgba(0,0,0,0.46)',
  skeleton: '#E0EBE9',
  skeletonHighlight: '#EAF5F3',
} as const;

type ColorRoles = { readonly [K in keyof typeof light]: string };

const dark = {
  ...brand,
  highlight: '#A8DFDC',
  onHighlight: '#173441',
  canvas: '#0D2029',
  surface: '#142E39',
  elevated: '#1C3A45',
  tint: '#1C3A45',
  text: '#F0F6F5',
  muted: '#ABC3CB',
  accent: '#A8DFDC',
  action: '#B83D1B',
  actionPressed: '#963016',
  onAction: '#FFFFFF',
  control: '#1C3A45',
  border: '#304D58',
  controlBorder: '#78959E',
  focus: '#A8DFDC',
  focusOnAction: '#FFFFFF',
  disabled: '#1C3A45',
  disabledText: '#ABC3CB',
  success: '#4ADE80',
  successSurface: '#17392E',
  warning: '#FBBF24',
  warningSurface: '#392D17',
  danger: '#F87171',
  dangerSurface: '#3B2433',
  info: '#A8DFDC',
  infoSurface: '#1C3A45',
  overlay: 'rgba(0,0,0,0.72)',
  skeleton: '#1C3A45',
  skeletonHighlight: '#304D58',
} as const satisfies ColorRoles;

export const themes = { light, dark } as const;
export type ThemeName = keyof typeof themes;
export type ThemeColorRole = keyof ColorRoles;
export type DesignTheme = ColorRoles;
